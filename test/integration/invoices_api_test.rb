require "test_helper"

class InvoicesApiTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  setup do
    @customer_user = create_user(role: "customer")
    @sub = contract!(customer: @customer_user.customer, plan: create_plan(cents: 7_990), on: Date.new(2026, 3, 10))
    @invoice = @sub.invoices.first
    travel_to Time.zone.local(2026, 3, 12, 10)
  end

  teardown { travel_back }

  test "customer pays own invoice with a simulated payment, replay is safe" do
    sign_in(@customer_user)
    key = new_key
    api(:post, "/api/v1/invoices/#{@invoice.id}/pay", params: { outcome: "succeeded", amount_cents: 7_990 }, idempotency_key: key)
    assert_response :created
    assert_equal true, json["simulated"]
    api(:post, "/api/v1/invoices/#{@invoice.id}/pay", params: { outcome: "succeeded", amount_cents: 7_990 }, idempotency_key: key)
    assert_response :created
    assert_equal "true", response.headers["Idempotent-Replayed"]
    api(:post, "/api/v1/invoices/#{@invoice.id}/pay", params: { outcome: "succeeded", amount_cents: 7_990 }, idempotency_key: new_key)
    assert_response :conflict
    assert_equal "invoice_paid", json.dig("error", "code")
    assert_equal 1, @invoice.payments.count
    api(:get, "/api/v1/notifications")
    assert(json["data"].any? { |n| n["kind"] == "payment_succeeded" })
  end

  test "invalid amount types are rejected" do
    sign_in(@customer_user)
    api(:post, "/api/v1/invoices/#{@invoice.id}/pay", params: { outcome: "succeeded", amount_cents: "79.90" }, idempotency_key: new_key)
    assert_response :unprocessable_entity
    assert_equal "invalid_amount", json.dig("error", "code")
  end

  test "invoice detail, filters and PDF download" do
    sign_in(create_user(role: "attendant"))
    api(:get, "/api/v1/invoices/#{@invoice.id}")
    assert_equal true, json["demonstration"]
    assert_equal 7_990, json["items"].sum { |i| i.dig("amount", "cents") }
    api(:get, "/api/v1/invoices", params: { status: "open", from: "2026-03-01", to: "2026-03-31" })
    assert_equal 1, json.dig("meta", "total")
    api(:get, "/api/v1/invoices", params: { from: "not-a-date" })
    assert_equal "invalid_date", json.dig("error", "code")
    get "/api/v1/invoices/#{@invoice.id}/pdf"
    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_match(/fatura-demonstrativa-TS-/, response.headers["Content-Disposition"])
  end

  test "overdue filter and admin void" do
    travel_to Time.zone.local(2026, 3, 20, 10) do
      sign_in(create_user(role: "admin"))
      api(:get, "/api/v1/invoices", params: { status: "overdue" })
      assert_equal [ @invoice.id ], json["data"].map { |i| i["id"] }
      assert_equal "overdue", json["data"].first["display_status"]
      api(:post, "/api/v1/invoices/#{@invoice.id}/void", params: { reason: "Teste de anulação" })
      assert_equal "void", json["status"]
      assert AuditEvent.where(action: "invoice.voided", target_id: @invoice.id).exists?
    end
  end

  test "manual billing run is admin-only, queued once per idempotency key" do
    travel_to Time.zone.local(2026, 4, 10, 10) do
      sign_in(create_user(role: "admin"))
      key = new_key
      assert_enqueued_jobs 1, only: BillingRunJob do
        api(:post, "/api/v1/invoices/billing_runs", params: {}, idempotency_key: key)
        assert_response :accepted
        assert_equal "enqueued", json["status"]
        first = json["job_id"]
        api(:post, "/api/v1/invoices/billing_runs", params: {}, idempotency_key: key)
        assert_equal "true", response.headers["Idempotent-Replayed"]
        assert_equal first, json["job_id"]
      end
      perform_enqueued_jobs
      assert_equal 2, @sub.invoices.count
    end
  end

  test "pending payments are resolved by staff" do
    sign_in(create_user(role: "attendant"))
    api(:post, "/api/v1/invoices/#{@invoice.id}/pay", params: { outcome: "pending", amount_cents: 7_990 }, idempotency_key: new_key)
    payment_id = json["id"]
    api(:post, "/api/v1/payments/#{payment_id}/resolve", params: { outcome: "failed" }, idempotency_key: new_key)
    assert_equal "failed", json["status"]
    api(:get, "/api/v1/payments", params: { invoice_id: @invoice.id })
    assert_equal 1, json.dig("meta", "total")
  end
end
