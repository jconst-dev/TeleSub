require "test_helper"

class ReportsAndAdminApiTest < ActionDispatch::IntegrationTest
  setup do
    @admin = create_user(role: "admin")
    customer = create_customer(name: "=HYPERLINK(\"http://evil\")")
    contract!(customer:, plan: create_plan(cents: 1_234), on: Date.new(2026, 3, 10))
    travel_to Time.zone.local(2026, 3, 20, 10)
    sign_in(@admin)
  end

  teardown { travel_back }

  test "summary JSON and CSV/PDF exports" do
    api(:get, "/api/v1/reports/summary", params: { from: "2026-03-01", to: "2026-03-20" })
    assert_equal 1_234, json["mrr_cents"]
    get "/api/v1/reports/export", params: { report: "summary", from: "2026-03-01", to: "2026-03-20" }
    assert_equal "text/csv", response.media_type
    assert_match(/mrr;1234/, response.body)
    get "/api/v1/reports/export", params: { report: "summary", format_type: "pdf", from: "2026-03-01", to: "2026-03-20" }
    assert_equal "application/pdf", response.media_type
  end

  test "invoice CSV has no personal data and neutralizes formulas" do
    get "/api/v1/reports/export", params: { report: "invoices", from: "2026-03-01", to: "2026-03-31" }
    assert_response :success
    assert_no_match(/HYPERLINK|@example\.test/, response.body)
    assert_match(/overdue;1234/, response.body)
    assert_equal "'=1+1", CsvExport.safe("=1+1")
    assert_equal "'-2", CsvExport.safe("-2")
    assert_equal "'@x", CsvExport.safe("@x")
    assert_equal "abc", CsvExport.safe("abc")
  end

  test "export rejects unknown reports and oversized ranges" do
    get "/api/v1/reports/export", params: { report: "users" }
    assert_response :unprocessable_entity
    get "/api/v1/reports/export", params: { report: "invoices", from: "2020-01-01", to: "2026-01-01" }
    assert_response :unprocessable_entity
  end

  test "settings read/update with validation and audit" do
    api(:get, "/api/v1/admin/settings")
    assert_equal 5, json["invoice_due_days"]
    api(:put, "/api/v1/admin/settings", params: { settings: { invoice_due_days: 0 } })
    assert_response :unprocessable_entity
    api(:put, "/api/v1/admin/settings", params: { settings: { invoice_due_days: 7, auto_suspend_enabled: true } })
    assert_equal [ 7, true ], json.values_at("invoice_due_days", "auto_suspend_enabled")
    assert AuditEvent.where(action: "settings.updated").exists?
  end

  test "audit log, failed jobs and reconciliation are listable" do
    api(:get, "/api/v1/admin/audit_events", params: { action_name: "auth.login" })
    assert_operator json.dig("meta", "total"), :>=, 1
    assert(json["data"].all? { |e| e["action"] == "auth.login" })
    api(:get, "/api/v1/admin/failed_jobs")
    assert_response :success
    api(:get, "/api/v1/admin/reconciliation")
    assert_response :success
  end

  test "admin manages accounts; customer accounts need a customer; passwords are validated" do
    customer = create_customer
    api(:post, "/api/v1/users", params: { user: { name: "Atendente", email: "at@example.test", role: "attendant", password: "senha-forte-para-teste" } })
    assert_response :created
    api(:post, "/api/v1/users", params: { user: { name: "Cliente", email: "cl@example.test", role: "customer", password: "senha-forte-para-teste" } })
    assert_response :unprocessable_entity
    api(:post, "/api/v1/users", params: { user: { name: "Cliente", email: "cl@example.test", role: "customer", customer_id: customer.id, password: "curta" } })
    assert_response :unprocessable_entity
    api(:post, "/api/v1/users", params: { user: { name: "Cliente", email: "cl@example.test", role: "customer", customer_id: customer.id, password: "senha-forte-para-teste" } })
    assert_response :created
    target = User.find(json["id"])
    Session.start!(user: target, ip_address: "1.1.1.1", user_agent: "x")
    api(:put, "/api/v1/users/#{target.id}", params: { user: { status: "disabled" } })
    assert_equal "disabled", json["status"]
    assert_equal 0, target.sessions.live.count, "disabling revokes sessions"
    assert AuditEvent.where(action: "user.updated", target_id: target.id).exists?
  end

  test "discounts: admin creates, values are immutable, attendants can read" do
    api(:post, "/api/v1/discounts", params: { discount: { code: "verao", name: "Verão", kind: "fixed", amount: "15.00", starts_on: "2026-03-01" } })
    assert_response :created
    assert_equal "VERAO", json["code"]
    id = json["id"]
    api(:put, "/api/v1/discounts/#{id}", params: { discount: { amount_cents: 1, kind: "percent", status: "archived" } })
    assert_equal [ 1_500, "fixed", "archived" ], [ json.dig("amount", "cents"), json["kind"], json["status"] ]
    api(:post, "/api/v1/discounts", params: { discount: { code: "x", name: "bad", kind: "percent", percent_bp: 20_000, starts_on: "2026-03-01" } })
    assert_response :unprocessable_entity
    sign_in(create_user(role: "attendant"))
    api(:get, "/api/v1/discounts")
    assert_response :success
    api(:post, "/api/v1/discounts", params: { discount: { code: "ATD", name: "x", kind: "fixed", amount: "1", starts_on: "2026-03-01" } })
    assert_response :forbidden
  end

  test "notifications are per customer, paginated and markable as read" do
    customer_user = create_user(role: "customer")
    contract!(customer: customer_user.customer, plan: create_plan, on: Date.new(2026, 3, 10))
    sign_in(customer_user)
    api(:get, "/api/v1/notifications")
    assert_operator json.dig("meta", "unread"), :>, 0
    first_id = json["data"].first["id"]
    api(:post, "/api/v1/notifications/#{first_id}/read")
    assert json["read_at"]
    api(:post, "/api/v1/notifications/read_all")
    api(:get, "/api/v1/notifications", params: { unread: "true" })
    assert_equal 0, json.dig("meta", "total")
    other = Notification.where.not(customer_id: customer_user.customer_id).first
    api(:post, "/api/v1/notifications/#{other.id}/read")
    assert_response :not_found
    sign_in(@admin)
    api(:get, "/api/v1/notifications")
    assert_response :forbidden
  end

  test "error envelope is uniform" do
    api(:get, "/api/v1/customers/0")
    assert_response :not_found
    assert_equal %w[code details message request_id], json["error"].keys.sort
    post "/api/v1/customers", params: "{bad json", headers: { "CONTENT_TYPE" => "application/json", "X-CSRF-Token" => @csrf_token }
    assert_response :bad_request
  end
end
