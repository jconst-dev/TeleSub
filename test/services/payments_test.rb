require "test_helper"

class PaymentsTest < ActiveSupport::TestCase
  setup do
    @sub = contract!(plan: create_plan(cents: 5_000), on: Date.new(2026, 3, 10))
    @invoice = @sub.invoices.first
    @actor = staff_actor
  end

  def pay(outcome, amount = @invoice.total_cents, invoice: @invoice)
    Payments::Simulate.call(invoice_id: invoice.id, outcome:, amount_cents: amount, actor: @actor)
  end

  def assert_domain_error(code, &block)
    error = assert_raises(DomainError, &block)
    assert_equal code, error.code
  end

  test "successful simulated payment settles the invoice once" do
    payment = pay("succeeded")
    assert payment.succeeded?
    assert payment.reference.start_with?("SIM-")
    assert @invoice.reload.paid?
    assert_domain_error("invoice_paid") { pay("succeeded") }
    assert_equal 1, @invoice.payments.count
    assert Notification.exists?(kind: "payment_succeeded")
  end

  test "failed payment keeps the invoice open and allows another attempt" do
    assert pay("failed").failed?
    assert @invoice.reload.open?
    assert pay("succeeded").succeeded?
  end

  test "amount must equal the total (no partial payments)" do
    assert_domain_error("amount_mismatch") { pay("succeeded", 4_999) }
    assert_domain_error("amount_mismatch") { pay("succeeded", 5_001) }
    assert_domain_error("invalid_outcome") { pay("chargeback") }
  end

  test "pending payment blocks another payment and voiding until resolved" do
    pending = pay("pending")
    assert_domain_error("payment_pending") { pay("succeeded") }
    assert_domain_error("payment_pending") { Invoices::Void.call(invoice_id: @invoice.id, actor: @actor, reason: "erro") }
    Payments::Resolve.call(payment_id: pending.id, outcome: "succeeded", actor: @actor)
    assert @invoice.reload.paid?
    assert_domain_error("payment_not_pending") { Payments::Resolve.call(payment_id: pending.id, outcome: "failed", actor: @actor) }
  end

  test "void invoices cannot be paid; paid invoices cannot be voided" do
    Invoices::Void.call(invoice_id: @invoice.id, actor: @actor, reason: "Emitida por engano")
    assert @invoice.reload.void?
    assert_domain_error("invoice_void") { pay("succeeded") }
    assert_domain_error("invoice_void") { Invoices::Void.call(invoice_id: @invoice.id, actor: @actor, reason: "x") }
    other = contract!(plan: create_plan(cents: 100), on: Date.new(2026, 3, 10)).invoices.first
    pay("succeeded", 100, invoice: other)
    assert_domain_error("invoice_paid") { Invoices::Void.call(invoice_id: other.id, actor: @actor, reason: "x") }
    assert_domain_error("reason_required") { Invoices::Void.call(invoice_id: other.id, actor: @actor, reason: " ") }
  end

  test "voiding releases one-off adjustments to the next invoice" do
    premium = create_plan(cents: 8_000)
    travel_to(Time.zone.local(2026, 3, 25, 10)) do
      Subscriptions::Change.call(subscription_id: @sub.id, actor: @actor, timing: "immediate", plan_id: premium.id, today: Date.new(2026, 3, 25))
    end
    travel_to(Time.zone.local(2026, 4, 10, 10)) { BillingRunJob.perform_now }
    second = @sub.invoices.order(:period_start).last
    assert_operator second.adjustments_cents, :>, 0
    Invoices::Void.call(invoice_id: second.id, actor: @actor, reason: "Correção")
    assert_equal second.adjustments_cents, @sub.adjustments.unbilled.sum(:amount_cents)
  end

  test "voiding the final invoice of a canceled contract writes its adjustments off instead of orphaning them" do
    premium = create_plan(cents: 8_000)
    travel_to(Time.zone.local(2026, 3, 25, 10)) do
      Subscriptions::Change.call(subscription_id: @sub.id, actor: @actor, timing: "immediate", plan_id: premium.id, today: Date.new(2026, 3, 25))
      Subscriptions::Cancel.call(subscription_id: @sub.id, actor: @actor, at: "now", reason: "Pedido", today: Date.new(2026, 3, 25))
    end
    final = @sub.invoices.find_by!(kind: "final")
    attached = SubscriptionAdjustment.where(invoice_id: final.id).count
    assert_operator attached, :>, 0

    Invoices::Void.call(invoice_id: final.id, actor: @actor, reason: "Correção")
    assert_equal attached, SubscriptionAdjustment.where(invoice_id: final.id).count
    assert_empty @sub.adjustments.unbilled
    assert_equal attached, AuditEvent.where(action: "invoice.voided").last.metadata["adjustments_written_off"]
  end

  test "simulated payments accept only the documented outcomes, and only on issued invoices" do
    assert_raises(DomainError) { pay("refunded") }.then { |e| assert_equal "invalid_outcome", e.code }
    pending = pay("pending")
    error = assert_raises(DomainError) { Payments::Resolve.call(payment_id: pending.id, outcome: "chargeback", actor: @actor) }
    assert_equal "invalid_outcome", error.code
    Payments::Resolve.call(payment_id: pending.id, outcome: "failed", actor: @actor)
    Invoices::Void.call(invoice_id: @invoice.id, actor: @actor, reason: "Correção")
    error = assert_raises(DomainError) { Invoices::Void.call(invoice_id: @invoice.id, actor: @actor, reason: "De novo") }
    assert_equal "invoice_void", error.code
  end

  test "overdue is derived from the due date; scan notifies once" do
    travel_to(Time.zone.local(2026, 3, 15, 10)) { assert_not @invoice.overdue? }
    travel_to(Time.zone.local(2026, 3, 16, 10)) do
      assert @invoice.overdue?
      assert_equal "overdue", @invoice.display_status
      Invoices::OverdueScan.call
      Invoices::OverdueScan.call
    end
    assert_equal 1, Notification.where(kind: "invoice_overdue").count
  end

  test "auto-suspension is off by default and respects the grace period when on" do
    travel_to(Time.zone.local(2026, 4, 5, 10)) { Invoices::OverdueScan.call }
    assert @sub.reload.active?
    AppSetting.instance.update!(auto_suspend_enabled: true, suspension_grace_days: 10)
    travel_to(Time.zone.local(2026, 3, 25, 10)) { assert_equal 0, Invoices::OverdueScan.call[:suspended] }
    travel_to(Time.zone.local(2026, 3, 26, 10)) { assert_equal 1, Invoices::OverdueScan.call[:suspended] }
    assert @sub.reload.suspended?
    assert_match(/Inadimplência/, @sub.suspension_reason)
  end

  test "resolving a pending payment after the invoice changed marks it failed" do
    pending = pay("pending")
    @invoice.payments.where(id: pending.id).update_all(status: "pending") # still pending
    Invoice.where(id: @invoice.id).update_all(status: "void", voided_at: Time.current, void_reason: "teste") # out-of-band change
    assert_domain_error("invoice_not_open") { Payments::Resolve.call(payment_id: pending.id, outcome: "succeeded", actor: @actor) }
    assert pending.reload.failed?
  end
end
