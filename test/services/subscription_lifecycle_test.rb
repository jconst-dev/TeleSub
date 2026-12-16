require "test_helper"

class SubscriptionLifecycleTest < ActiveSupport::TestCase
  setup do
    @customer = create_customer
    @basic = create_plan(name: "Básico", cents: 10_000)
    @premium = create_plan(name: "Premium", cents: 16_000)
    @extra = create_service(name: "Esportes", cents: 3_000)
    @actor = staff_actor
  end

  def on(date, &block) = travel_to(date.in_time_zone.change(hour: 10), &block)

  def assert_domain_error(code, &block)
    error = assert_raises(DomainError, &block)
    assert_equal code, error.code
  end

  test "create + activate snapshots items, opens the first cycle and issues the first invoice" do
    sub = contract!(customer: @customer, plan: @basic, extras: [ @extra ], on: Date.new(2026, 1, 31))
    assert sub.active?
    assert_equal [ Date.new(2026, 1, 31), Date.new(2026, 2, 28) ], [ sub.current_period_start, sub.current_period_end ]
    assert_equal 13_000, sub.recurring_cents
    invoice = sub.invoices.sole
    assert_equal [ 13_000, "open", Date.new(2026, 2, 5) ], [ invoice.total_cents, invoice.status, invoice.due_on ]
    assert_equal %w[create activate], sub.changes_log.map(&:action)
    assert Notification.exists?(customer: @customer, kind: "invoice_issued")
  end

  test "create pending then activate later re-dates the never-billed items" do
    sub = contract!(customer: @customer, plan: @basic, activate: false, on: Date.new(2026, 3, 1))
    assert sub.pending?
    assert_empty sub.invoices
    on(Date.new(2026, 3, 5)) { Subscriptions::Activate.call(subscription_id: sub.id, actor: @actor, today: Date.new(2026, 3, 5)) }
    sub.reload
    assert_equal Date.new(2026, 3, 5), sub.anchor_on
    assert_equal [ Date.new(2026, 3, 5) ], sub.items.map(&:starts_on)
  end

  test "quote fingerprint mismatch returns conflict" do
    assert_domain_error("quote_outdated") do
      Subscriptions::Create.call(customer_id: @customer.id, actor: @actor, plan_id: @basic.id, quote_fingerprint: "stale", today: Date.new(2026, 3, 1))
    end
  end

  test "immediate upgrade books proration adjustments (R$100 -> R$160, 15/30 days = +R$30)" do
    sub = contract!(customer: @customer, plan: @basic, on: Date.new(2026, 4, 1))
    on(Date.new(2026, 4, 16)) do
      Subscriptions::Change.call(subscription_id: sub.id, actor: @actor, timing: "immediate", plan_id: @premium.id, today: Date.new(2026, 4, 16))
    end
    sub.reload
    assert_equal @premium.id, sub.subscription_plan_id
    assert_equal 3_000, sub.adjustments.sum(:amount_cents)
    assert_equal [ Date.new(2026, 4, 16) ], sub.items.reject(&:open?).map(&:ends_on)
    on(Date.new(2026, 5, 1)) { Billing.catch_up!(sub.reload, today: Date.new(2026, 5, 1)) }
    next_invoice = sub.invoices.order(:period_start).last
    assert_equal 16_000 + 3_000, next_invoice.total_cents
    assert_equal 0, sub.adjustments.unbilled.count
  end

  test "downgrade credit is applied to the next invoice and never paid out" do
    cheap = create_plan(cents: 1_000)
    sub = contract!(customer: @customer, plan: @premium, on: Date.new(2026, 4, 1))
    on(Date.new(2026, 4, 2)) do
      Subscriptions::Change.call(subscription_id: sub.id, actor: @actor, timing: "immediate", plan_id: cheap.id, today: Date.new(2026, 4, 2))
    end
    credit = sub.reload.adjustments.sum(:amount_cents)
    assert_equal(-MoneyMath.prorate(16_000, 29, 30) + MoneyMath.prorate(1_000, 29, 30), credit)
    on(Date.new(2026, 5, 1)) { Billing.catch_up!(sub.reload, today: Date.new(2026, 5, 1)) }
    invoice = sub.invoices.order(:period_start).last
    assert_equal 0, invoice.total_cents
    assert invoice.paid?, "zero invoice settles without a payment"
    assert_empty invoice.payments
    carry = sub.adjustments.unbilled.sole
    assert_equal "credit_carryover", carry.kind
    assert_equal credit + 1_000, carry.amount_cents
  end

  test "changing to the same contract is rejected; extras included in a new pack are dropped" do
    sub = contract!(customer: @customer, plan: @basic, extras: [ @extra ], on: Date.new(2026, 4, 1))
    on(Date.new(2026, 4, 5)) do
      assert_domain_error("no_change") do
        Subscriptions::Change.call(subscription_id: sub.id, actor: @actor, timing: "immediate", plan_id: @basic.id, extra_ids: [ @extra.id ], today: Date.new(2026, 4, 5))
      end
      pack = create_pack(services: [ @extra ], cents: 12_000)
      Subscriptions::Change.call(subscription_id: sub.id, actor: @actor, timing: "immediate", pack_id: pack.id, extra_ids: [ @extra.id ], today: Date.new(2026, 4, 5))
    end
    sub.reload
    assert_equal [ "pack" ], sub.open_items.map(&:kind)
    assert_nil sub.subscription_plan_id
  end

  test "scheduled change applies at the boundary without proration and can be discarded" do
    sub = contract!(customer: @customer, plan: @basic, on: Date.new(2026, 4, 1))
    on(Date.new(2026, 4, 10)) do
      Subscriptions::Change.call(subscription_id: sub.id, actor: @actor, timing: "next_cycle", plan_id: @premium.id, today: Date.new(2026, 4, 10))
    end
    assert_equal Date.new(2026, 5, 1), sub.reload.scheduled_change.effective_on
    assert_empty sub.adjustments
    on(Date.new(2026, 5, 1)) { Billing.catch_up!(sub.reload, today: Date.new(2026, 5, 1)) }
    sub.reload
    assert_equal @premium.id, sub.subscription_plan_id
    assert_equal 16_000, sub.invoices.order(:period_start).last.total_cents
    assert_nil sub.scheduled_change

    on(Date.new(2026, 5, 3)) do
      Subscriptions::Change.call(subscription_id: sub.id, actor: @actor, timing: "next_cycle", plan_id: @basic.id, today: Date.new(2026, 5, 3))
      Subscriptions::DiscardScheduled.call(subscription_id: sub.id, actor: @actor, today: Date.new(2026, 5, 3))
      assert_domain_error("nothing_scheduled") { Subscriptions::DiscardScheduled.call(subscription_id: sub.id, actor: @actor) }
    end
  end

  test "scheduled change to an item archived before the boundary is discarded, billing continues" do
    sub = contract!(customer: @customer, plan: @basic, on: Date.new(2026, 4, 1))
    on(Date.new(2026, 4, 10)) do
      Subscriptions::Change.call(subscription_id: sub.id, actor: @actor, timing: "next_cycle", plan_id: @premium.id, today: Date.new(2026, 4, 10))
    end
    @premium.update!(status: "archived")
    on(Date.new(2026, 5, 1)) { Billing.catch_up!(sub.reload, today: Date.new(2026, 5, 1)) }
    sub.reload
    assert_equal @basic.id, sub.subscription_plan_id
    assert_equal "discarded", sub.changes_log.find { |c| c.action == "schedule_change" }.status
    assert_equal 2, sub.invoices.count
  end

  test "cancel at period end stops renewal at the boundary; canceled is terminal" do
    sub = contract!(customer: @customer, plan: @basic, on: Date.new(2026, 4, 1))
    on(Date.new(2026, 4, 20)) do
      Subscriptions::Cancel.call(subscription_id: sub.id, actor: @actor, at: "period_end", reason: "Mudança", today: Date.new(2026, 4, 20))
    end
    assert sub.reload.active?
    on(Date.new(2026, 6, 1)) { Billing.catch_up!(sub.reload, today: Date.new(2026, 6, 1)) }
    sub.reload
    assert sub.canceled?
    assert_equal Date.new(2026, 5, 1), sub.canceled_on
    assert_equal 1, sub.invoices.count, "no cycle after the effective cancellation"
    %w[suspend reactivate].each do |_|
      assert_domain_error("invalid_transition") { Subscriptions::Suspend.call(subscription_id: sub.id, actor: @actor, reason: "x") }
    end
    assert_domain_error("invalid_transition") { Subscriptions::Cancel.call(subscription_id: sub.id, actor: @actor, at: "now", reason: "x") }
    assert_domain_error("invalid_transition") { Subscriptions::Change.call(subscription_id: sub.id, actor: @actor, timing: "immediate", plan_id: @premium.id) }
  end

  test "immediate cancel bills pending adjustments on a final invoice and keeps history" do
    sub = contract!(customer: @customer, plan: @basic, on: Date.new(2026, 4, 1))
    on(Date.new(2026, 4, 16)) do
      Subscriptions::Change.call(subscription_id: sub.id, actor: @actor, timing: "immediate", plan_id: @premium.id, today: Date.new(2026, 4, 16))
      Subscriptions::Cancel.call(subscription_id: sub.id, actor: @actor, at: "now", reason: "Pedido do cliente", today: Date.new(2026, 4, 16))
    end
    sub.reload
    assert sub.canceled?
    final = sub.invoices.find_by(kind: "final")
    assert_equal 3_000, final.total_cents
    assert(sub.items.all? { |i| i.ends_on == Date.new(2026, 4, 16) })
    assert_equal %w[create activate change cancel], sub.changes_log.map(&:action)
  end

  test "suspend and reactivate; no renewal while suspended; overdue invoices block reactivation" do
    sub = contract!(customer: @customer, plan: @basic, on: Date.new(2026, 4, 1))
    assert_domain_error("reason_required") { Subscriptions::Suspend.call(subscription_id: sub.id, actor: @actor, reason: "") }
    on(Date.new(2026, 4, 3)) { Subscriptions::Suspend.call(subscription_id: sub.id, actor: @actor, reason: "Pedido", today: Date.new(2026, 4, 3)) }
    on(Date.new(2026, 5, 20)) do
      BillingRunJob.perform_now("2026-05-20")
      assert_equal 1, sub.reload.invoices.count, "suspended contracts do not renew"
      assert_domain_error("overdue_invoices") { Subscriptions::Reactivate.call(subscription_id: sub.id, actor: @actor, today: Date.new(2026, 5, 20)) }
      invoice = sub.invoices.first
      Payments::Simulate.call(invoice_id: invoice.id, outcome: "succeeded", amount_cents: invoice.total_cents, actor: @actor)
      Subscriptions::Reactivate.call(subscription_id: sub.id, actor: @actor, today: Date.new(2026, 5, 20))
    end
    sub.reload
    assert sub.active?
    assert_equal [ Date.new(2026, 5, 1), Date.new(2026, 6, 1) ], [ sub.current_period_start, sub.current_period_end ]
    assert_equal MoneyMath.prorate(10_000, 12, 31), sub.adjustments.unbilled.sum(:amount_cents), "remaining days of the current period"
  end

  test "an immediate change supersedes a pending next-cycle change, but not a scheduled cancellation" do
    sub = contract!(customer: @customer, plan: @basic, on: Date.new(2026, 4, 1))
    on(Date.new(2026, 4, 10)) do
      Subscriptions::Change.call(subscription_id: sub.id, actor: @actor, timing: "next_cycle", plan_id: @basic.id, extra_ids: [ @extra.id ],
                                 today: Date.new(2026, 4, 10))
      Subscriptions::Change.call(subscription_id: sub.id, actor: @actor, timing: "immediate", plan_id: @premium.id, today: Date.new(2026, 4, 10))
    end
    superseded = sub.changes_log.find_by(action: "schedule_change")
    assert_equal [ "discarded", "superseded" ], [ superseded.status, superseded.payload["discard_reason"] ]
    on(Date.new(2026, 5, 1)) { Billing.catch_up!(sub.reload, today: Date.new(2026, 5, 1)) }
    assert_equal @premium.id, sub.reload.subscription_plan_id, "the boundary must not revert the immediate change"

    on(Date.new(2026, 5, 5)) do
      Subscriptions::Cancel.call(subscription_id: sub.id, actor: @actor, at: "period_end", reason: "Pedido", today: Date.new(2026, 5, 5))
      Subscriptions::Change.call(subscription_id: sub.id, actor: @actor, timing: "immediate", plan_id: @basic.id, today: Date.new(2026, 5, 5))
    end
    assert_equal "schedule_cancel", sub.reload.scheduled_change.action
  end

  test "cancel at period end on a suspended contract whose period is over takes effect today, not in the past" do
    sub = contract!(customer: @customer, plan: @basic, on: Date.new(2026, 3, 1))
    on(Date.new(2026, 3, 10)) { Subscriptions::Suspend.call(subscription_id: sub.id, actor: @actor, reason: "Pedido", today: Date.new(2026, 3, 10)) }
    on(Date.new(2026, 6, 15)) do
      Subscriptions::Cancel.call(subscription_id: sub.id, actor: @actor, at: "period_end", reason: "Pedido", today: Date.new(2026, 6, 15))
    end
    sub.reload
    assert sub.canceled?
    assert_equal Date.new(2026, 6, 15), sub.canceled_on

    other = contract!(customer: @customer, plan: @basic, on: Date.new(2026, 3, 1))
    on(Date.new(2026, 3, 10)) do
      Subscriptions::Suspend.call(subscription_id: other.id, actor: @actor, reason: "Pedido", today: Date.new(2026, 3, 10))
      Subscriptions::Cancel.call(subscription_id: other.id, actor: @actor, at: "period_end", reason: "Pedido", today: Date.new(2026, 3, 10))
    end
    assert_equal Date.new(2026, 4, 1), other.reload.scheduled_change.effective_on, "period not over yet: scheduled for its end"
  end

  test "reactivation discards a plan change that fell due during the suspension and refuses a due cancellation" do
    sub = contract!(customer: @customer, plan: @basic, on: Date.new(2026, 4, 1))
    on(Date.new(2026, 4, 10)) do
      Subscriptions::Change.call(subscription_id: sub.id, actor: @actor, timing: "next_cycle", plan_id: @premium.id, today: Date.new(2026, 4, 10))
      Subscriptions::Suspend.call(subscription_id: sub.id, actor: @actor, reason: "Pedido", today: Date.new(2026, 4, 10))
    end
    paid = sub.invoices.first
    Payments::Simulate.call(invoice_id: paid.id, outcome: "succeeded", amount_cents: paid.total_cents, actor: @actor)
    on(Date.new(2026, 5, 20)) { Subscriptions::Reactivate.call(subscription_id: sub.id, actor: @actor, today: Date.new(2026, 5, 20)) }
    sub.reload
    assert_nil sub.scheduled_change
    assert_equal "suspended", sub.changes_log.find_by(action: "schedule_change").payload["discard_reason"]
    on(Date.new(2026, 6, 1)) { Billing.catch_up!(sub, today: Date.new(2026, 6, 1)) }
    assert_equal @basic.id, sub.reload.subscription_plan_id

    other = contract!(customer: @customer, plan: @basic, on: Date.new(2026, 4, 1))
    on(Date.new(2026, 4, 10)) do
      Subscriptions::Cancel.call(subscription_id: other.id, actor: @actor, at: "period_end", reason: "Pedido", today: Date.new(2026, 4, 10))
      Subscriptions::Suspend.call(subscription_id: other.id, actor: @actor, reason: "Pedido", today: Date.new(2026, 4, 10))
    end
    invoice = other.invoices.first
    Payments::Simulate.call(invoice_id: invoice.id, outcome: "succeeded", amount_cents: invoice.total_cents, actor: @actor)
    on(Date.new(2026, 5, 20)) do
      assert_domain_error("cancellation_due") { Subscriptions::Reactivate.call(subscription_id: other.id, actor: @actor, today: Date.new(2026, 5, 20)) }
    end
    assert other.reload.suspended?
  end

  test "guard rails: cancel needs a reason, identical scheduled change is refused, inactive customers are not activated" do
    sub = contract!(customer: @customer, plan: @basic, on: Date.new(2026, 4, 1))
    on(Date.new(2026, 4, 10)) do
      assert_domain_error("reason_required") { Subscriptions::Cancel.call(subscription_id: sub.id, actor: @actor, at: "now", reason: " ") }
      assert_domain_error("no_change") do
        Subscriptions::Change.call(subscription_id: sub.id, actor: @actor, timing: "next_cycle", plan_id: @basic.id, today: Date.new(2026, 4, 10))
      end
    end

    pending = contract!(customer: @customer, plan: @basic, activate: false, on: Date.new(2026, 4, 1))
    @customer.update!(status: "inactive")
    on(Date.new(2026, 4, 2)) do
      assert_domain_error("customer_inactive") { Subscriptions::Activate.call(subscription_id: pending.id, actor: @actor, today: Date.new(2026, 4, 2)) }
    end
    assert pending.reload.pending?
  end

  test "a scheduled cancellation that falls due during the cancel request's catch-up wins" do
    sub = contract!(customer: @customer, plan: @basic, on: Date.new(2026, 4, 1))
    on(Date.new(2026, 4, 10)) do
      Subscriptions::Cancel.call(subscription_id: sub.id, actor: @actor, at: "period_end", reason: "Pedido", today: Date.new(2026, 4, 10))
    end
    on(Date.new(2026, 5, 3)) do
      result = Subscriptions::Cancel.call(subscription_id: sub.id, actor: @actor, at: "now", reason: "Outro", today: Date.new(2026, 5, 3))
      assert result.canceled?
    end
    sub.reload
    assert_equal [ Date.new(2026, 5, 1), "Pedido" ], [ sub.canceled_on, sub.cancellation_reason ]
    assert_equal 1, sub.invoices.where(kind: "recurring").count, "no cycle billed after the scheduled end"
  end

  test "a credit larger than the final invoice is forfeited, never paid out" do
    sub = contract!(customer: @customer, plan: @premium, on: Date.new(2026, 4, 1))
    on(Date.new(2026, 4, 5)) do
      Subscriptions::Change.call(subscription_id: sub.id, actor: @actor, timing: "immediate", plan_id: @basic.id, today: Date.new(2026, 4, 5))
      Subscriptions::Cancel.call(subscription_id: sub.id, actor: @actor, at: "now", reason: "Pedido", today: Date.new(2026, 4, 5))
    end
    final = sub.reload.invoices.find_by!(kind: "final")
    assert_equal 0, final.total_cents
    assert(final.items.any? { |i| i.description.include?("não reembolsável") })
  end

  test "transition matrix: only allowed transitions succeed" do
    pending = contract!(customer: @customer, plan: @basic, activate: false, on: Date.new(2026, 4, 1))
    on(Date.new(2026, 4, 2)) do
      assert_domain_error("invalid_transition") { Subscriptions::Suspend.call(subscription_id: pending.id, actor: @actor, reason: "x") }
      assert_domain_error("invalid_transition") { Subscriptions::Reactivate.call(subscription_id: pending.id, actor: @actor) }
      assert_domain_error("invalid_transition") { Subscriptions::Change.call(subscription_id: pending.id, actor: @actor, timing: "immediate", plan_id: @premium.id) }
      Subscriptions::Cancel.call(subscription_id: pending.id, actor: @actor, at: "period_end", reason: "Desistiu", today: Date.new(2026, 4, 2))
      assert pending.reload.canceled?, "pending contracts cancel immediately"
      assert_domain_error("invalid_transition") { Subscriptions::Activate.call(subscription_id: pending.id, actor: @actor) }
    end
    active = contract!(customer: @customer, plan: @basic, on: Date.new(2026, 4, 1))
    on(Date.new(2026, 4, 2)) do
      assert_domain_error("invalid_transition") { Subscriptions::Activate.call(subscription_id: active.id, actor: @actor) }
      assert_domain_error("invalid_transition") { Subscriptions::Reactivate.call(subscription_id: active.id, actor: @actor) }
      assert_domain_error("invalid_timing") { Subscriptions::Change.call(subscription_id: active.id, actor: @actor, timing: "yesterday", plan_id: @premium.id) }
      assert_domain_error("invalid_timing") { Subscriptions::Cancel.call(subscription_id: active.id, actor: @actor, at: "later", reason: "x") }
    end
  end

  test "a customer may hold several distinct contracts" do
    contract!(customer: @customer, plan: @basic)
    contract!(customer: @customer, plan: @basic)
    assert_equal 2, @customer.subscriptions.count
  end
end
