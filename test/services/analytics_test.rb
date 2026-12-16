require "test_helper"

# Fixture with totals computed by hand (see comments) and reconciled against
# the persisted invoices and payments.
class AnalyticsTest < ActiveSupport::TestCase
  setup do
    @actor = staff_actor
    basic = create_plan(name: "Básico", cents: 10_000)
    premium = create_plan(name: "Premium", cents: 20_000)
    extra = create_service(name: "Esportes", cents: 3_000)
    Discount.create!(code: "DEZ", name: "10%", kind: "percent", percent_bp: 1_000, starts_on: Date.new(2026, 1, 1))

    @a = contract!(plan: basic, extras: [ extra ], on: Date.new(2026, 3, 1))           # 13.000
    @b = contract!(plan: premium, on: Date.new(2026, 3, 5), discount_code: "DEZ")      # 20.000 - 2.000 = 18.000
    @c = contract!(plan: basic, on: Date.new(2026, 3, 10))                             # 10.000, canceled 2026-04-15
    @d = contract!(plan: basic, on: Date.new(2026, 4, 20))                             # activated after the April base
    contract!(plan: premium, activate: false, on: Date.new(2026, 3, 1))                # pending: never counted

    travel_to(Time.zone.local(2026, 4, 15, 10)) do
      Subscriptions::Cancel.call(subscription_id: @c.id, actor: @actor, at: "now", reason: "Churn", today: Date.new(2026, 4, 15))
    end
    travel_to(Time.zone.local(2026, 4, 10, 10)) do
      inv = @a.invoices.first
      Payments::Simulate.call(invoice_id: inv.id, outcome: "succeeded", amount_cents: inv.total_cents, actor: @actor)
    end
    travel_to(Time.zone.local(2026, 4, 30, 10)) { BillingRunJob.perform_now("2026-04-30") }
  end

  test "MRR, active base and average ticket on a reference date" do
    mrr = AnalyticsQuery.new.mrr(on: Date.new(2026, 4, 30))
    # a 13.000 + b 18.000 + d 10.000 (c canceled on 04-15)
    assert_equal({ active: 3, mrr_cents: 41_000 }, mrr)
    summary = AnalyticsQuery.new.summary(from: Date.new(2026, 4, 1), to: Date.new(2026, 4, 30))
    assert_equal 13_667, summary[:average_ticket_cents] # 41.000 / 3 = 13.666,67 -> half-up
  end

  test "MRR excludes canceled, pending and not-yet-active contracts at earlier dates" do
    assert_equal({ active: 3, mrr_cents: 41_000 }, AnalyticsQuery.new.mrr(on: Date.new(2026, 4, 1)))  # a, b, c
    assert_equal({ active: 1, mrr_cents: 13_000 }, AnalyticsQuery.new.mrr(on: Date.new(2026, 3, 1)))
    assert_equal({ active: 0, mrr_cents: 0 }, AnalyticsQuery.new.mrr(on: Date.new(2026, 2, 28)))
  end

  test "received equals succeeded simulated payments in the period" do
    q = AnalyticsQuery.new
    assert_equal 13_000, q.received_cents(from: Date.new(2026, 4, 1), to: Date.new(2026, 4, 30))
    assert_equal 0, q.received_cents(from: Date.new(2026, 3, 1), to: Date.new(2026, 3, 31))
    assert_equal Payment.where(status: "succeeded").sum(:amount_cents), q.received_cents(from: Date.new(2026, 1, 1), to: Date.new(2026, 12, 31))
  end

  test "churn over April: 1 cancellation out of 3 active at the start" do
    assert_equal({ starting_base: 3, canceled: 1, rate_bp: 3_333 }, AnalyticsQuery.new.churn(from: Date.new(2026, 4, 1), to: Date.new(2026, 4, 30)))
  end

  test "delinquency and invoice status totals reconcile with invoices" do
    on = Date.new(2026, 4, 30)
    q = AnalyticsQuery.new
    expected_overdue = Invoice.overdue(on)
    assert_equal({ overdue_invoices: expected_overdue.count, overdue_cents: expected_overdue.sum(:total_cents) }, q.delinquency(on:))
    by_status = q.invoices_by_status(on:)
    assert_equal Invoice.count, by_status.sum { |r| r[:count] }
    assert_equal Invoice.sum(:total_cents), by_status.sum { |r| r[:total_cents] }
  end

  test "top products and base evolution" do
    top = AnalyticsQuery.new.top_products(on: Date.new(2026, 4, 30))
    assert_equal [ [ "Básico", 2 ], [ "Premium", 1 ] ], top.map { |t| [ t[:name], t[:active_contracts] ] }
    evolution = AnalyticsQuery.new.base_evolution(to: Date.new(2026, 4, 30), months: 3)
    assert_equal [ [ "2026-02-28", 0 ], [ "2026-03-31", 3 ], [ "2026-04-30", 3 ] ], evolution.map { |e| [ e[:month_end], e[:active_contracts] ] }
  end

  test "range validation" do
    assert_raises(DomainError) { AnalyticsQuery.new.summary(from: Date.new(2026, 5, 1), to: Date.new(2026, 4, 1)) }
    assert_raises(DomainError) { AnalyticsQuery.new.summary(from: Date.new(2024, 1, 1), to: Date.new(2026, 4, 1)) }
  end
end
