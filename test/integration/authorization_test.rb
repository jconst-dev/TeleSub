require "test_helper"

# Authorization matrix and IDOR checks across the three roles.
class AuthorizationTest < ActionDispatch::IntegrationTest
  setup do
    @admin = create_user(role: "admin")
    @attendant = create_user(role: "attendant")
    @alice = create_user(role: "customer")
    @bob = create_user(role: "customer")
    @plan = create_plan(cents: 5_000)
    @alice_sub = contract!(customer: @alice.customer, plan: @plan)
    @bob_sub = contract!(customer: @bob.customer, plan: @plan)
    @bob_invoice = @bob_sub.invoices.first
  end

  test "anonymous requests to every protected endpoint get 401" do
    %w[/api/v1/customers /api/v1/plans /api/v1/subscriptions /api/v1/invoices /api/v1/payments /api/v1/users
       /api/v1/admin/settings /api/v1/admin/audit_events /api/v1/reports/summary /api/v1/notifications].each do |path|
      get path, as: :json
      assert_response :unauthorized, path
    end
  end

  test "customer sees only own records in lists" do
    sign_in(@alice)
    api(:get, "/api/v1/subscriptions")
    assert_equal [ @alice_sub.id ], json["data"].map { |s| s["id"] }
    api(:get, "/api/v1/invoices")
    assert_equal [ @alice.customer_id ], json["data"].map { |i| i["customer_id"] }.uniq
    api(:get, "/api/v1/customers")
    assert_response :forbidden
  end

  test "customer cannot read or act on another customer's records (IDOR)" do
    sign_in(@alice)
    api(:get, "/api/v1/subscriptions/#{@bob_sub.id}")
    assert_response :not_found
    api(:get, "/api/v1/invoices/#{@bob_invoice.id}")
    assert_response :not_found
    api(:get, "/api/v1/invoices/#{@bob_invoice.id}/pdf")
    assert_response :not_found
    api(:post, "/api/v1/invoices/#{@bob_invoice.id}/pay", params: { outcome: "succeeded", amount_cents: @bob_invoice.total_cents }, idempotency_key: new_key)
    assert_response :not_found
    api(:get, "/api/v1/customers/#{@bob.customer_id}")
    assert_response :not_found
    api(:post, "/api/v1/subscriptions/#{@bob_sub.id}/cancel", params: { at: "period_end", reason: "x" }, idempotency_key: new_key)
    assert_response :not_found
    assert @bob_invoice.reload.open?
  end

  test "customer cannot contract for others, change immediately, suspend or manage catalog" do
    sign_in(@alice)
    api(:post, "/api/v1/subscriptions", params: { customer_id: @alice.customer_id, plan_id: @plan.id }, idempotency_key: new_key)
    assert_response :forbidden
    api(:post, "/api/v1/subscriptions/#{@alice_sub.id}/change", params: { timing: "immediate", plan_id: @plan.id }, idempotency_key: new_key)
    assert_response :forbidden
    api(:post, "/api/v1/subscriptions/#{@alice_sub.id}/suspend", params: { reason: "x" })
    assert_response :forbidden
    api(:post, "/api/v1/subscriptions/#{@alice_sub.id}/cancel", params: { at: "now", reason: "x" }, idempotency_key: new_key)
    assert_response :forbidden
    api(:post, "/api/v1/plans", params: { plan: { name: "Hack" }, price: "1.00" })
    assert_response :forbidden
    api(:post, "/api/v1/invoices/#{@alice_sub.invoices.first.id}/void", params: { reason: "x" })
    assert_response :forbidden
  end

  test "customer may request end-of-cycle cancellation of own contract" do
    sign_in(@alice)
    api(:post, "/api/v1/subscriptions/#{@alice_sub.id}/cancel", params: { at: "period_end", reason: "Mudança" }, idempotency_key: new_key)
    assert_response :success
    assert_equal "schedule_cancel", json.dig("scheduled_change", "action")
  end

  test "customer cannot undo or replace a change scheduled by staff, but may withdraw their own" do
    sign_in(@attendant)
    api(:post, "/api/v1/subscriptions/#{@alice_sub.id}/cancel", params: { at: "period_end", reason: "Inadimplência" }, idempotency_key: new_key)
    assert_response :success

    sign_in(@alice)
    api(:delete, "/api/v1/subscriptions/#{@alice_sub.id}/scheduled_change")
    assert_response :forbidden
    other_plan = create_plan(cents: 7_000)
    api(:post, "/api/v1/subscriptions/#{@alice_sub.id}/change", params: { timing: "next_cycle", plan_id: other_plan.id }, idempotency_key: new_key)
    assert_response :forbidden
    assert_equal "schedule_cancel", @alice_sub.reload.scheduled_change.action

    sign_in(@attendant)
    api(:delete, "/api/v1/subscriptions/#{@alice_sub.id}/scheduled_change")
    assert_response :success
    sign_in(@alice)
    api(:post, "/api/v1/subscriptions/#{@alice_sub.id}/cancel", params: { at: "period_end", reason: "Mudança" }, idempotency_key: new_key)
    assert_response :success
    api(:delete, "/api/v1/subscriptions/#{@alice_sub.id}/scheduled_change")
    assert_response :success
  end

  test "customer cannot escalate privileges or reach admin areas" do
    sign_in(@alice)
    api(:post, "/api/v1/users", params: { user: { name: "Eu", email: "eu@example.test", role: "admin", password: "x" * 14 } })
    assert_response :forbidden
    api(:put, "/api/v1/users/#{@alice.id}", params: { user: { role: "admin" } })
    assert_response :not_found # accounts are outside a customer's scope
    assert @alice.reload.customer?
    %w[/api/v1/admin/settings /api/v1/admin/audit_events /api/v1/admin/failed_jobs /api/v1/admin/reconciliation /api/v1/reports/summary].each do |path|
      api(:get, path)
      assert_response :forbidden, path
    end
  end

  test "customer_id in params does not grant access" do
    sign_in(@alice)
    api(:get, "/api/v1/invoices", params: { customer_id: @bob.customer_id })
    assert_equal [], json["data"]
  end

  test "attendant operates customers and contracts but not catalog, accounts or settings" do
    sign_in(@attendant)
    api(:get, "/api/v1/customers")
    assert_response :success
    api(:get, "/api/v1/subscriptions/#{@bob_sub.id}")
    assert_response :success
    api(:post, "/api/v1/plans", params: { plan: { name: "Novo" }, price: "1.00" })
    assert_response :forbidden
    api(:get, "/api/v1/users")
    assert_response :forbidden
    api(:put, "/api/v1/admin/settings", params: { settings: { invoice_due_days: 10 } })
    assert_response :forbidden
    api(:post, "/api/v1/invoices/#{@bob_invoice.id}/void", params: { reason: "x" })
    assert_response :forbidden
    api(:get, "/api/v1/reports/summary")
    assert_response :success
  end

  test "admin cannot change own role or status" do
    sign_in(@admin)
    api(:put, "/api/v1/users/#{@admin.id}", params: { user: { role: "attendant" } })
    assert_response :forbidden
    api(:put, "/api/v1/users/#{@attendant.id}", params: { user: { role: "admin" } })
    assert_response :success
  end

  test "mass assignment of protected attributes is ignored" do
    sign_in(@attendant)
    customer = create_customer
    api(:put, "/api/v1/customers/#{customer.id}", params: { customer: { name: "Novo Nome", lock_version: 0, id: 999, created_at: "2000-01-01" } })
    assert_response :success
    assert_equal customer.id, json["id"]
    assert_equal customer.created_at.to_i, customer.reload.created_at.to_i
  end

  test "customers only see active catalog items" do
    archived = create_plan
    archived.update!(status: "archived")
    sign_in(@alice)
    api(:get, "/api/v1/plans")
    ids = json["data"].map { |p| p["id"] }
    assert_includes ids, @plan.id
    assert_not_includes ids, archived.id
    api(:get, "/api/v1/plans/#{archived.id}")
    assert_response :not_found
  end
end
