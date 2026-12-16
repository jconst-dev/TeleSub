require "test_helper"

class ErrorMappingAndAdminTest < ActionDispatch::IntegrationTest
  setup do
    @admin = create_user(role: "admin")
    sign_in(@admin)
  end

  def raise_wrapped(cause_class)
    ->(*) do
      begin
        raise cause_class, "low-level detail"
      rescue cause_class
        raise ActiveRecord::StatementInvalid, "wrapped"
      end
    end
  end

  test "database integrity violations map to 422 without leaking SQL" do
    with_stub(Customer, :create!, raise_wrapped(PG::CheckViolation)) do
      api(:post, "/api/v1/customers", params: { customer: { name: "X", email: "x@example.test", age: 30 } })
    end
    assert_response :unprocessable_entity
    assert_equal "constraint_violation", json.dig("error", "code")
    assert_no_match(/low-level/, response.body)
  end

  test "statement timeouts map to 503" do
    with_stub(Customer, :create!, raise_wrapped(PG::QueryCanceled)) do
      api(:post, "/api/v1/customers", params: { customer: { name: "X", email: "x@example.test", age: 30 } })
    end
    assert_response :service_unavailable
    assert_equal "timeout", json.dig("error", "code")
  end

  test "unexpected errors return a generic 500 with a request id" do
    ENV["API_RESCUE_500"] = "1"
    with_stub(Customer, :create!, ->(*) { raise "secret internal detail" }) do
      api(:post, "/api/v1/customers", params: { customer: { name: "X", email: "x@example.test", age: 30 } })
    end
    assert_response :internal_server_error
    assert_equal "internal_error", json.dig("error", "code")
    assert json.dig("error", "request_id").present?
    assert_no_match(/secret/, response.body)
  ensure
    ENV.delete("API_RESCUE_500")
  end

  test "other database errors are not misreported as integrity violations" do
    ENV["API_RESCUE_500"] = "1"
    with_stub(Customer, :create!, raise_wrapped(PG::UndefinedTable)) do
      api(:post, "/api/v1/customers", params: { customer: { name: "X", email: "x@example.test", age: 30 } })
    end
    assert_response :internal_server_error
  ensure
    ENV.delete("API_RESCUE_500")
  end

  test "a failed job can be listed and retried by an admin, with audit" do
    job = SolidQueue::Job.create!(queue_name: "billing", class_name: "BillingRunJob", arguments: { "arguments" => [] }, priority: 0)
    job.ready_execution&.destroy!
    failed = SolidQueue::FailedExecution.create!(job:, exception: RuntimeError.new("boom"))

    api(:get, "/api/v1/admin/failed_jobs")
    row = json["data"].find { |f| f["id"] == failed.id }
    assert_equal [ "BillingRunJob", "billing" ], row.values_at("class_name", "queue")
    assert_equal "RuntimeError: boom", row["error"]

    api(:post, "/api/v1/admin/failed_jobs/#{failed.id}/retry")
    assert_response :accepted
    assert_not SolidQueue::FailedExecution.exists?(failed.id)
    assert SolidQueue::ReadyExecution.exists?(job_id: job.id)
    assert AuditEvent.exists?(action: "job.retried")
  end

  test "reconciliation entries and audit filters are exposed to admins only" do
    MigrationReconciliationEntry.create!(migration_name: "test", entity_type: "Customer", entity_id: 1, issue: "invalid_age", details: { "age" => 5 })
    api(:get, "/api/v1/admin/reconciliation")
    assert_equal "invalid_age", json["data"].last["issue"]

    customer = create_customer
    AuditEvent.record!("customer.created", actor: @admin, target: customer)
    api(:get, "/api/v1/admin/audit_events", params: { target_type: "Customer", target_id: customer.id, actor_id: @admin.id })
    assert_equal [ "customer.created" ], json["data"].map { |e| e["action"] }

    sign_in(create_user(role: "attendant"))
    api(:get, "/api/v1/admin/reconciliation")
    assert_response :forbidden
  end

  test "admin reads accounts by role and by id; role changes end the target's sessions" do
    attendant = create_user(role: "attendant")
    session = Session.start!(user: attendant, ip_address: "1.1.1.1", user_agent: "x").first
    api(:get, "/api/v1/users", params: { role: "attendant" })
    assert(json["data"].all? { |u| u["role"] == "attendant" })
    api(:get, "/api/v1/users/#{attendant.id}")
    assert_equal attendant.email, json["email"]

    api(:put, "/api/v1/users/#{attendant.id}", params: { user: { role: "admin" } })
    assert_response :success
    assert session.reload.revoked_at.present?
  end

  test "admin metrics report worker heartbeat, queue sizes and the last billing run" do
    SolidQueue::Process.create!(kind: "Worker", pid: 123, hostname: "w1", name: "worker-1", last_heartbeat_at: 1.minute.ago)
    BillingRunJob.perform_now(Clock.today.iso8601)
    api(:get, "/api/v1/admin/metrics")
    assert_response :success
    assert json.dig("worker", "alive")
    assert_equal 0, json.dig("jobs", "failed")
    assert_equal Clock.today.iso8601, json.dig("billing", "last_run", "date")

    sign_in(create_user(role: "attendant"))
    api(:get, "/api/v1/admin/metrics")
    assert_response :forbidden
  end

  test "admin metrics on a fresh install: no worker heartbeat and no billing run yet" do
    api(:get, "/api/v1/admin/metrics")
    assert_response :success
    assert_equal({ "alive" => false, "last_heartbeat_at" => nil }, json["worker"])
    assert_nil json.dig("jobs", "oldest_ready_seconds")
    assert_equal({ "last_run_at" => nil, "last_run" => nil }, json["billing"])

    SolidQueue::Process.create!(kind: "Worker", pid: 9, hostname: "w9", name: "worker-9", last_heartbeat_at: 10.minutes.ago)
    api(:get, "/api/v1/admin/metrics")
    assert_equal false, json.dig("worker", "alive"), "a stale heartbeat is not a live worker"
  end

  test "users can revoke their own current session" do
    api(:get, "/api/v1/auth/sessions")
    current = json["data"].find { |s| s["current"] }
    api(:delete, "/api/v1/auth/sessions/#{current['id']}")
    assert_response :no_content
    api(:get, "/api/v1/auth/session")
    assert_response :unauthorized
  end
end
