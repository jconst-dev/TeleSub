require "test_helper"

class PricingTest < ActiveSupport::TestCase
  Item = Struct.new(:description, :unit_price_cents, :catalog_ref)

  def item(cents, ref = [ "SubscriptionPlan", 1 ], desc = "Item") = Item.new(desc, cents, ref)

  test "plan R$100 to R$160 with 15 of 30 days left yields R$30 adjustment" do
    lines = Pricing.proration(removed: [ item(10_000) ], added: [ item(16_000) ], effective_on: Date.new(2026, 4, 16),
                              period_start: Date.new(2026, 4, 1), period_end: Date.new(2026, 5, 1))
    assert_equal [ -5_000, 8_000 ], lines.map { |l| l[:amount_cents] }
    assert_equal 3_000, lines.sum { |l| l[:amount_cents] }
  end

  test "downgrade produces net credit; first day swaps the full price" do
    down = Pricing.proration(removed: [ item(16_000) ], added: [ item(10_000) ], effective_on: Date.new(2026, 4, 16),
                             period_start: Date.new(2026, 4, 1), period_end: Date.new(2026, 5, 1))
    assert_equal(-3_000, down.sum { |l| l[:amount_cents] })
    full = Pricing.proration(removed: [ item(10_000) ], added: [ item(16_000) ], effective_on: Date.new(2026, 4, 1),
                             period_start: Date.new(2026, 4, 1), period_end: Date.new(2026, 5, 1))
    assert_equal 6_000, full.sum { |l| l[:amount_cents] }
  end

  test "last day of period prorates one day; outside period is rejected" do
    lines = Pricing.proration(removed: [], added: [ item(3_000) ], effective_on: Date.new(2026, 2, 28),
                              period_start: Date.new(2026, 2, 1), period_end: Date.new(2026, 3, 1))
    assert_equal [ 107 ], lines.map { |l| l[:amount_cents] } # 3000/28 = 107.14
    assert_raises(ArgumentError) do
      Pricing.proration(removed: [], added: [ item(1) ], effective_on: Date.new(2026, 3, 1), period_start: Date.new(2026, 2, 1), period_end: Date.new(2026, 3, 1))
    end
  end

  test "multiple changes in one cycle charge exactly the days used" do
    ps = Date.new(2026, 4, 1)
    pe = Date.new(2026, 5, 1)
    a = item(10_000, [ "SubscriptionPlan", 1 ])
    b = item(16_000, [ "SubscriptionPlan", 2 ])
    c = item(4_000, [ "SubscriptionPlan", 3 ])
    first = Pricing.proration(removed: [ a ], added: [ b ], effective_on: Date.new(2026, 4, 16), period_start: ps, period_end: pe)
    second = Pricing.proration(removed: [ b ], added: [ c ], effective_on: Date.new(2026, 4, 21), period_start: ps, period_end: pe)
    paid = 10_000 + (first + second).sum { |l| l[:amount_cents] }
    used = MoneyMath.prorate(10_000, 15, 30) + MoneyMath.prorate(16_000, 5, 30) + MoneyMath.prorate(4_000, 10, 30)
    assert_in_delta used, paid, 2, "rounding per line may differ by at most one cent per line"
  end

  test "breakdown: subtotal, percent discount on scope and adjustments" do
    discount = Discount.new(code: "PLAN10", name: "x", kind: "percent", percent_bp: 1_000, scope_type: "SubscriptionPlan", scope_id: 1,
                            starts_on: Date.new(2026, 1, 1), status: "active")
    adjustments = [ Struct.new(:id, :description, :amount_cents).new(9, "Ajuste", -500) ]
    b = Pricing.breakdown(recurring: [ item(10_000), item(2_000, [ "AdditionalService", 5 ]) ], discount:, on: Date.new(2026, 3, 1), adjustments:)
    assert_equal 12_000, b.subtotal_cents
    assert_equal 1_000, b.discount_cents
    assert_equal(-500, b.adjustments_cents)
    assert_equal 10_500, b.total_cents
    assert_equal b.total_cents, b.lines.sum(&:amount_cents), "total is the sum of the lines"
  end

  test "fixed discount is capped at the eligible subtotal and ignored outside validity" do
    discount = Discount.new(code: "BIG", name: "x", kind: "fixed", amount_cents: 50_000, scope_type: "all",
                            starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 6, 1), status: "active")
    b = Pricing.breakdown(recurring: [ item(3_000) ], discount:, on: Date.new(2026, 3, 1))
    assert_equal 3_000, b.discount_cents
    assert_equal 0, b.total_cents
    later = Pricing.breakdown(recurring: [ item(3_000) ], discount:, on: Date.new(2026, 6, 1))
    assert_equal 0, later.discount_cents
  end

  test "property: totals equal the sum of lines and are never negative without adjustments" do
    rng = Random.new(42)
    200.times do
      items = Array.new(rng.rand(1..6)) { |i| item(rng.rand(0..MoneyMath::MAX_CENTS / 100), [ "AdditionalService", i ]) }
      discount = if rng.rand < 0.5
        Discount.new(code: "P", name: "x", kind: "percent", percent_bp: rng.rand(1..10_000), scope_type: "all", starts_on: Date.new(2026, 1, 1), status: "active")
      else
        Discount.new(code: "F", name: "x", kind: "fixed", amount_cents: rng.rand(1..MoneyMath::MAX_CENTS), scope_type: "all", starts_on: Date.new(2026, 1, 1), status: "active")
      end
      b = Pricing.breakdown(recurring: items, discount:, on: Date.new(2026, 3, 1))
      assert_equal b.total_cents, b.lines.sum(&:amount_cents)
      assert_operator b.total_cents, :>=, 0
      assert_operator b.discount_cents, :<=, b.subtotal_cents
      assert b.lines.all? { |l| l.amount_cents.is_a?(Integer) }
    end
  end

  test "rejects invalid cents in snapshots" do
    assert_raises(ArgumentError) { Pricing.breakdown(recurring: [ item(-1) ]) }
    assert_raises(ArgumentError) { Pricing.breakdown(recurring: [ item(10.5) ]) }
    assert_raises(ArgumentError) { Pricing.breakdown(recurring: [ item(MoneyMath::MAX_CENTS + 1) ]) }
  end
end
