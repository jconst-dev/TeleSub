require "test_helper"

class ModelRulesTest < ActiveSupport::TestCase
  test "a subscription needs exactly one base product at the model level too" do
    customer = create_customer
    plan = create_plan
    pack = create_pack(services: [ create_service ])
    assert_not Subscription.new(customer:, status: "pending").valid?
    both = Subscription.new(customer:, status: "pending", subscription_plan: plan, pack:)
    assert_not both.valid?
    assert_includes both.errors.details[:base].map { |e| e[:error] }, :plan_xor_pack
    assert Subscription.new(customer:, status: "pending", pack:).valid?
  end

  test "staff accounts cannot be linked to a customer and e-mails are unique ignoring case" do
    staff = User.new(name: "Staff", email: "staff@example.test", role: "attendant", password: "long-enough-pass", customer: create_customer)
    assert_not staff.valid?
    assert staff.errors.key?(:customer)
    create_user(email: "Repetido@Example.test")
    dup = User.new(name: "Outro", email: "repetido@example.test", role: "admin", password: "long-enough-pass")
    assert_not dup.valid?
    assert dup.errors.key?(:email)
  end

  test "price versions need an end after the start" do
    version = PriceVersion.new(item: create_plan, amount_cents: 100, starts_on: Date.new(2026, 5, 1), ends_on: Date.new(2026, 5, 1))
    assert_not version.valid?
    assert version.errors.key?(:ends_on)
  end

  test "a discount scoped to another product adds no discount line" do
    other_plan = create_plan
    discount = Discount.create!(code: "SO#{unique_suffix.upcase}", name: "Só outro plano", kind: "percent", percent_bp: 5_000,
                                scope_type: "SubscriptionPlan", scope_id: other_plan.id, starts_on: Date.new(2026, 1, 1))
    item = Struct.new(:unit_price_cents, :description, :catalog_ref).new(10_000, "Plano", [ "SubscriptionPlan", 0 ])
    breakdown = Pricing.breakdown(recurring: [ item ], discount:, on: Date.new(2026, 3, 1))
    assert_equal [ 0, 10_000 ], [ breakdown.discount_cents, breakdown.total_cents ]
    assert_equal %w[recurring], breakdown.lines.map(&:kind)
  end

  test "proration skips lines that round to zero cents" do
    tiny = Struct.new(:unit_price_cents, :description).new(1, "Item de 1 centavo")
    big = Struct.new(:unit_price_cents, :description).new(3_100, "Item")
    lines = Pricing.proration(removed: [ tiny ], added: [ tiny, big ], effective_on: Date.new(2026, 3, 30),
                              period_start: Date.new(2026, 3, 1), period_end: Date.new(2026, 4, 1))
    assert_equal [ [ "proration_charge", 200 ] ], lines.map { |l| [ l[:kind], l[:amount_cents] ] }
  end

  test "a change identical to the current contract is rejected" do
    plan = create_plan
    sub = contract!(plan:, on: Date.new(2026, 3, 10))
    error = travel_to(Time.zone.local(2026, 3, 12, 10)) do
      assert_raises(DomainError) do
        Subscriptions::Change.call(subscription_id: sub.id, actor: staff_actor, timing: "immediate", plan_id: plan.id, today: Date.new(2026, 3, 12))
      end
    end
    assert_equal "no_change", error.code
  end
end
