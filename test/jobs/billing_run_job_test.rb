require "test_helper"

class BillingRunJobTest < ActiveJob::TestCase
  setup do
    @plan = create_plan(cents: 10_000)
    @actor = staff_actor
  end

  def at(date, &block) = travel_to(date.in_time_zone.change(hour: 10), &block)

  test "a failing contract is reported and does not stop the others" do
    good = contract!(plan: @plan, on: Date.new(2026, 3, 10))
    bad = contract!(plan: @plan, on: Date.new(2026, 3, 10))
    original = Billing.method(:catch_up!)
    stats = at(Date.new(2026, 4, 10)) do
      with_stub(Billing, :catch_up!, lambda { |subscription, **kw|
        raise ActiveRecord::RecordInvalid, Customer.new if subscription.id == bad.id

        original.call(subscription, **kw)
      }) { BillingRunJob.perform_now("2026-04-10") }
    end
    assert_equal [ 1, 1 ], [ stats[:processed], stats[:invoices] ]
    assert_equal [ bad.id ], stats[:failures].map { |f| f[:subscription_id] }
    assert_equal 2, good.invoices.count
    assert_equal 1, bad.invoices.count
    event = AuditEvent.where(action: "billing.run").last
    assert_equal 1, event.metadata["failures"].size
  end

  test "a scheduled cancellation still takes effect on a suspended contract" do
    sub = contract!(plan: @plan, on: Date.new(2026, 3, 10))
    at(Date.new(2026, 3, 15)) do
      Subscriptions::Cancel.call(subscription_id: sub.id, actor: @actor, at: "period_end", reason: "Mudança", today: Date.new(2026, 3, 15))
      Subscriptions::Suspend.call(subscription_id: sub.id, actor: @actor, reason: "Inadimplência", today: Date.new(2026, 3, 15))
    end
    at(Date.new(2026, 4, 10)) { BillingRunJob.perform_now("2026-04-10") }
    sub.reload
    assert sub.canceled?
    assert_equal Date.new(2026, 4, 10), sub.canceled_on
    assert_equal "applied", sub.changes_log.find_by(action: "schedule_cancel").status
    assert_equal 1, sub.invoices.where(kind: "recurring").count, "a suspended contract does not renew"
  end

  test "a scheduled plan change on a suspended contract is discarded, not applied" do
    premium = create_plan(cents: 20_000)
    sub = contract!(plan: @plan, on: Date.new(2026, 3, 10))
    at(Date.new(2026, 3, 15)) do
      Subscriptions::Change.call(subscription_id: sub.id, actor: @actor, timing: "next_cycle", plan_id: premium.id, today: Date.new(2026, 3, 15))
      Subscriptions::Suspend.call(subscription_id: sub.id, actor: @actor, reason: "Inadimplência", today: Date.new(2026, 3, 15))
    end
    at(Date.new(2026, 4, 12)) { BillingRunJob.perform_now("2026-04-12") }
    sub.reload
    assert sub.suspended?
    change = sub.changes_log.find_by(action: "schedule_change")
    assert_equal [ "discarded", "suspended" ], [ change.status, change.payload["discard_reason"] ]
    assert_equal [ @plan.id ], sub.open_items.map { |i| i.catalog_ref.last }
  end
end
