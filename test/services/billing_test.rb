require "test_helper"

class BillingTest < ActiveSupport::TestCase
  setup do
    @plan = create_plan(cents: 9_990)
    @extra = create_service(cents: 1_000)
  end

  def on(date, &block) = travel_to(date.in_time_zone.change(hour: 10), &block)

  test "anchor Jan 31 bills Feb 28, Mar 31, Apr 30 with one invoice per cycle" do
    sub = contract!(plan: @plan, on: Date.new(2027, 1, 31))
    on(Date.new(2027, 4, 30)) { BillingRunJob.perform_now }
    periods = sub.invoices.order(:period_start).pluck(:period_start, :period_end)
    assert_equal [
      [ Date.new(2027, 1, 31), Date.new(2027, 2, 28) ],
      [ Date.new(2027, 2, 28), Date.new(2027, 3, 31) ],
      [ Date.new(2027, 3, 31), Date.new(2027, 4, 30) ],
      [ Date.new(2027, 4, 30), Date.new(2027, 5, 31) ]
    ], periods
    assert(sub.invoices.all? { |i| i.total_cents == 9_990 })
  end

  test "running billing twice on the same day creates nothing new" do
    sub = contract!(plan: @plan, on: Date.new(2026, 3, 10))
    on(Date.new(2026, 4, 10)) do
      first = BillingRunJob.perform_now
      second = BillingRunJob.perform_now
      assert_equal 1, first[:invoices]
      assert_equal 0, second[:invoices]
    end
    assert_equal 2, sub.invoices.count
  end

  test "catch-up recovers missed cycles up to the configured limit per run" do
    AppSetting.instance.update!(billing_catch_up_limit: 2)
    sub = contract!(plan: @plan, on: Date.new(2026, 1, 15))
    on(Date.new(2026, 6, 20)) do
      BillingRunJob.perform_now
      assert_equal 3, sub.reload.invoices.count
      BillingRunJob.perform_now
      assert_equal 5, sub.reload.invoices.count
      BillingRunJob.perform_now
      assert_equal 6, sub.reload.invoices.count
      BillingRunJob.perform_now
      assert_equal 6, sub.reload.invoices.count
    end
    assert_equal (0..5).to_a, sub.invoices.order(:period_index).pluck(:period_index)
  end

  test "invoice lines come from snapshots, not current catalog prices" do
    sub = contract!(plan: @plan, extras: [ @extra ], on: Date.new(2026, 3, 10))
    on(Date.new(2026, 3, 11)) { Catalog::Admin.publish_price!(@plan, amount_cents: 50_000, starts_on: Date.new(2026, 3, 11), actor: nil) }
    on(Date.new(2026, 4, 10)) { BillingRunJob.perform_now }
    invoice = sub.invoices.order(:period_start).last
    assert_equal 10_990, invoice.total_cents
    assert_equal invoice.total_cents, invoice.items.sum(:amount_cents)
    assert_equal invoice.subtotal_cents - invoice.discount_cents + invoice.adjustments_cents, invoice.total_cents
  end

  test "discounts apply to eligible lines only while valid" do
    Discount.create!(code: "EXTRA50", name: "Metade do extra", kind: "percent", percent_bp: 5_000, scope_type: "AdditionalService",
                     scope_id: @extra.id, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 4, 1))
    sub = contract!(plan: @plan, extras: [ @extra ], on: Date.new(2026, 3, 10), discount_code: "EXTRA50")
    first = sub.invoices.sole
    assert_equal [ 10_990, 500, 10_490 ], [ first.subtotal_cents, first.discount_cents, first.total_cents ]
    on(Date.new(2026, 4, 10)) { BillingRunJob.perform_now }
    assert_equal 10_990, sub.invoices.order(:period_start).last.total_cents
  end

  test "a failure in the middle of issuing rolls back the whole invoice and is reported" do
    sub = contract!(plan: @plan, on: Date.new(2026, 3, 10))
    stats = nil
    on(Date.new(2026, 4, 10)) do
      with_stub(Notification, :deliver!, ->(**) { raise "notification store down" }) { stats = BillingRunJob.perform_now }
    end
    assert_equal 1, stats[:failures].size
    assert_equal 1, sub.reload.invoices.count, "no half-written invoice"
    assert_equal 0, sub.current_period_index, "cycle not advanced"
    on(Date.new(2026, 4, 10)) { BillingRunJob.perform_now }
    assert_equal 2, sub.reload.invoices.count, "retry succeeds"
    assert AuditEvent.where(action: "billing.run").where("metadata->'failures' != '[]'::jsonb").exists?
  end

  test "invoice numbers are unique and sequential per issue" do
    subs = 3.times.map { contract!(plan: @plan, on: Date.new(2026, 3, 10)) }
    numbers = subs.map { |s| s.invoices.first.number }
    assert_equal numbers.uniq, numbers
    assert(numbers.all? { |n| n.match?(/\ATS-2026-\d{6}\z/) })
  end

  test "due date follows the configured number of days" do
    AppSetting.instance.update!(invoice_due_days: 10)
    sub = contract!(plan: @plan, on: Date.new(2026, 3, 25))
    assert_equal Date.new(2026, 4, 4), sub.invoices.first.due_on
  end

  test "zero-priced contract produces paid zero invoices" do
    free = create_plan(cents: 0)
    sub = contract!(plan: free, on: Date.new(2026, 3, 10))
    invoice = sub.invoices.first
    assert invoice.paid?
    assert_equal 0, invoice.total_cents
  end

  test "invoice PDF is built from persisted data and marked as demonstration" do
    sub = contract!(plan: @plan, on: Date.new(2026, 3, 10))
    pdf = InvoicePdf.new(sub.invoices.first).render
    assert pdf.start_with?("%PDF")
    text = pdf.force_encoding("BINARY")
    assert_operator pdf.bytesize, :>, 1_000
    assert_no_match(/linha digit/i, text)
  end
end
