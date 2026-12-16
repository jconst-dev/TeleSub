require "test_helper"

class DiscountTest < ActiveSupport::TestCase
  def build(**attrs)
    Discount.new({ code: "D#{unique_suffix.upcase}", name: "Desconto", kind: "percent", percent_bp: 1_000,
                   scope_type: "all", starts_on: Date.new(2026, 1, 1) }.merge(attrs))
  end

  test "percent and fixed discounts carry exactly one value" do
    assert build.valid?
    assert_not build(amount_cents: 500).valid?
    assert build(kind: "fixed", percent_bp: nil, amount_cents: 500).valid?
    assert_not build(kind: "fixed", amount_cents: 500).valid?
  end

  test "scope must point to an existing item of the right type, and 'all' takes no id" do
    plan = create_plan
    assert build(scope_type: "SubscriptionPlan", scope_id: plan.id).valid?
    assert_not build(scope_type: "SubscriptionPlan", scope_id: 0).valid?
    assert_not build(scope_type: "all", scope_id: plan.id).valid?
    assert_not build(scope_type: "Customer", scope_id: 1).valid?
  end

  test "end date must be after the start and codes are unique case-insensitively" do
    assert_not build(ends_on: Date.new(2026, 1, 1)).valid?
    build(code: "PROMO").save!
    assert_not build(code: "promo").valid?
  end

  test "amount never exceeds the eligible value and nothing applies to zero" do
    fixed = build(kind: "fixed", percent_bp: nil, amount_cents: 5_000)
    assert_equal 3_000, fixed.amount_for(3_000)
    assert_equal 0, fixed.amount_for(0)
    assert_equal 333, build(percent_bp: 1_000).amount_for(3_333) # 333.3 → half-up → 333
    assert_equal 334, build(percent_bp: 1_000).amount_for(3_335) # 333.5 → 334
  end

  test "validity window is half-open and archived discounts never apply" do
    d = build(ends_on: Date.new(2026, 2, 1))
    assert d.valid_on?(Date.new(2026, 1, 31))
    assert_not d.valid_on?(Date.new(2026, 2, 1))
    assert_not d.valid_on?(Date.new(2025, 12, 31))
    d.status = "archived"
    assert_not d.valid_on?(Date.new(2026, 1, 15))
  end
end
