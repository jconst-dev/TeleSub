require "test_helper"

# Each case from the Phase 0 characterization of the original challenge API,
# mapped to the corrected v1 behavior.
class LegacyRegressionTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 3, 10, 10)
    sign_in(create_user(role: "attendant"))
    @customer = create_customer
    @plan = create_plan(cents: 5_000)
    @filmes = create_service(cents: 2_000)
    @esportes = create_service(cents: 1_500)
    @pack = create_pack(cents: 8_000, services: [ @filmes ])
  end

  teardown { travel_back }

  def sign(params)
    api(:post, "/api/v1/subscriptions", params: { customer_id: @customer.id }.merge(params), idempotency_key: new_key)
  end

  test "age 17/18 rule preserved" do
    api(:post, "/api/v1/customers", params: { customer: { name: "A", email: "a@x.test", age: 17 } })
    assert_response :unprocessable_entity
    api(:post, "/api/v1/customers", params: { customer: { name: "Bea", email: "b@x.test", age: 18 } })
    assert_response :created
  end

  test "plan-only contract total (was 65.00 with one extra)" do
    sign(plan_id: @plan.id, extra_ids: [ @esportes.id ])
    assert_equal 6_500, json.dig("recurring", "cents")
  end

  test "FIXED: pack-only contract works (was a 500 NOT NULL violation)" do
    sign(pack_id: @pack.id)
    assert_response :created
    assert_equal "pack", json.dig("base", "kind")
  end

  test "both or neither still rejected" do
    sign(plan_id: @plan.id, pack_id: @pack.id)
    assert_equal "plan_xor_pack", json.dig("error", "code")
    sign({})
    assert_equal "plan_xor_pack", json.dig("error", "code")
  end

  test "FIXED: repeated extras charged once (was charged twice)" do
    sign(plan_id: @plan.id, extra_ids: [ @esportes.id, @esportes.id ])
    assert_equal 6_500, json.dig("recurring", "cents")
  end

  test "FIXED: unknown extras rejected (were silently ignored)" do
    sign(plan_id: @plan.id, extra_ids: [ 999_999 ])
    assert_response :unprocessable_entity
    assert_equal "unknown_extras", json.dig("error", "code")
  end

  test "PRESERVED: extra included in the pack is not charged (now reachable)" do
    sign(pack_id: @pack.id, extra_ids: [ @filmes.id ])
    assert_equal 8_000, json.dig("recurring", "cents")
  end

  test "FIXED: contract keeps its price after a catalog change (was recalculated)" do
    sign(plan_id: @plan.id)
    id = json["id"]
    Catalog::Admin.publish_price!(@plan, amount_cents: 7_000, starts_on: Date.new(2026, 3, 10), actor: nil)
    api(:get, "/api/v1/subscriptions/#{id}")
    assert_equal 5_000, json.dig("recurring", "cents")
  end

  test "FIXED: referenced catalog items return 409 instead of a 500 FK error; contracts are canceled, not destroyed" do
    sign(plan_id: @plan.id)
    id = json["id"]
    sign_in(create_user(role: "admin"))
    api(:delete, "/api/v1/plans/#{@plan.id}")
    assert_response :conflict
    api(:post, "/api/v1/subscriptions/#{id}/cancel", params: { at: "now", reason: "Teste" }, idempotency_key: new_key)
    assert_equal "canceled", json["status"]
    assert Subscription.exists?(id)
  end

  test "FIXED: endpoints are no longer anonymous" do
    reset!
    get "/api/v1/customers", as: :json
    assert_response :unauthorized
    get "/users", as: :json
    assert_response :not_found
  end
end
