require "test_helper"

class SubscriptionsApiTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 3, 10, 10)
    sign_in(create_user(role: "attendant"))
    @customer = create_customer
    @plan = create_plan(cents: 10_000)
    @premium = create_plan(cents: 16_000)
    @extra = create_service(cents: 2_500)
  end

  teardown { travel_back }

  def create_sub(key: new_key, **params)
    api(:post, "/api/v1/subscriptions", params: { customer_id: @customer.id, plan_id: @plan.id }.merge(params), idempotency_key: key)
  end

  test "quote then contract with the quote fingerprint" do
    api(:post, "/api/v1/quote", params: { plan_id: @plan.id, extra_ids: [ @extra.id, @extra.id ] })
    assert_response :success
    assert_equal 12_500, json.dig("total", "cents")
    assert_equal [ @extra.id ], json["duplicate_extra_ids"]
    fingerprint = json["fingerprint"]
    create_sub(extra_ids: [ @extra.id ], quote_fingerprint: fingerprint)
    assert_response :created
    assert_equal "active", json["status"]
    assert_equal 12_500, json.dig("recurring", "cents")
    assert_equal 2, json["items"].size
  end

  test "contracting requires an Idempotency-Key" do
    api(:post, "/api/v1/subscriptions", params: { customer_id: @customer.id, plan_id: @plan.id })
    assert_response :bad_request
    assert_equal "idempotency_key_required", json.dig("error", "code")
  end

  test "same key + same payload replays; same key + different payload conflicts" do
    key = new_key
    create_sub(key:)
    assert_response :created
    first = json
    create_sub(key:)
    assert_response :created
    assert_equal "true", response.headers["Idempotent-Replayed"]
    assert_equal first["id"], json["id"]
    assert_equal 1, Subscription.where(customer: @customer).count
    create_sub(key:, plan_id: @premium.id)
    assert_response :conflict
    assert_equal "idempotency_key_reused", json.dig("error", "code")
  end

  test "keys are scoped per user" do
    key = new_key
    create_sub(key:)
    sign_in(create_user(role: "attendant"))
    create_sub(key:)
    assert_response :created
    assert_equal 2, Subscription.where(customer: @customer).count
  end

  test "a key still processing conflicts; an abandoned one is resumed by exactly one retry" do
    key = new_key
    create_sub(key:)
    record = IdempotencyRecord.find_by!(key:)
    record.update_columns(state: "processing", response_status: nil, response_body: nil, updated_at: 1.minute.ago)

    create_sub(key:)
    assert_response :conflict
    assert_equal "idempotency_in_progress", json.dig("error", "code")

    record.update_columns(updated_at: 10.minutes.ago)
    stale = IdempotencyRecord.find(record.id)
    taker = Class.new { include Idempotent }.new
    assert taker.send(:take_over_stale!, stale), "first retry takes the abandoned key"
    assert_not taker.send(:take_over_stale!, stale), "a concurrent retry with the same snapshot loses"

    record.update_columns(updated_at: 10.minutes.ago)
    create_sub(key:)
    assert_response :created
    assert_equal "completed", record.reload.state
  end

  test "failed attempt releases the key for a corrected retry" do
    key = new_key
    create_sub(key:, plan_id: 0)
    assert_response :unprocessable_entity
    assert_equal "unknown_plan", json.dig("error", "code")
    assert_not IdempotencyRecord.exists?(key:)
  end

  test "change, schedule, cancel flows through the API with history" do
    create_sub
    id = json["id"]
    travel_to Time.zone.local(2026, 3, 25, 10) do
      attendant = create_user(role: "attendant")
      sign_in(attendant)
      api(:post, "/api/v1/subscriptions/#{id}/change", params: { timing: "immediate", plan_id: @premium.id, reason: "Upgrade" }, idempotency_key: new_key)
      assert_response :success
      assert(json["unbilled_adjustments"].any? { |a| a["kind"] == "proration_charge" })
      api(:post, "/api/v1/subscriptions/#{id}/change", params: { timing: "next_cycle", plan_id: @plan.id, extra_ids: [ @extra.id ] }, idempotency_key: new_key)
      assert_equal "schedule_change", json.dig("scheduled_change", "action")
      assert_equal attendant.id, json.dig("scheduled_change", "actor_id")
      api(:delete, "/api/v1/subscriptions/#{id}/scheduled_change")
      assert_nil json["scheduled_change"]
      api(:post, "/api/v1/subscriptions/#{id}/suspend", params: { reason: "Viagem" })
      assert_equal "suspended", json["status"]
      api(:post, "/api/v1/subscriptions/#{id}/reactivate", params: {}, idempotency_key: new_key)
      assert_response :conflict
      assert_equal "overdue_invoices", json.dig("error", "code")
      invoice = Invoice.find_by!(subscription_id: id, period_index: 0)
      api(:post, "/api/v1/invoices/#{invoice.id}/pay", params: { outcome: "succeeded", amount_cents: invoice.total_cents }, idempotency_key: new_key)
      api(:post, "/api/v1/subscriptions/#{id}/reactivate", params: {}, idempotency_key: new_key)
      assert_equal "active", json["status"]
      api(:post, "/api/v1/subscriptions/#{id}/cancel", params: { at: "now", reason: "Encerrado" }, idempotency_key: new_key)
      assert_equal "canceled", json["status"]
      assert_equal %w[cancel reactivate suspend discard_scheduled schedule_change change activate create], json["history"].map { |h| h["action"] }
      api(:post, "/api/v1/subscriptions/#{id}/suspend", params: { reason: "x" })
      assert_response :conflict
      assert_equal "invalid_transition", json.dig("error", "code")
    end
  end

  test "list filters by status and searches by customer" do
    create_sub
    api(:get, "/api/v1/subscriptions", params: { status: "active", q: @customer.name })
    assert_equal 1, json.dig("meta", "total")
  end
end
