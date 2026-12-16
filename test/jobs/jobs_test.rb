require "test_helper"

class JobsTest < ActiveJob::TestCase
  test "maintenance purges expired idempotency records and old sessions" do
    user = create_user
    IdempotencyRecord.create!(user:, operation: "x", key: "old-key-123", request_hash: "h", expires_at: 1.hour.ago)
    IdempotencyRecord.create!(user:, operation: "x", key: "new-key-123", request_hash: "h", expires_at: 1.hour.from_now)
    old = Session.start!(user:, ip_address: "1.1.1.1", user_agent: "x").first
    old.update_columns(expires_at: 10.days.ago)
    result = MaintenanceJob.perform_now
    assert_equal({ idempotency: 1, sessions: 1 }, result)
  end

  test "notification e-mail job is disabled without SMTP and sends once when enabled" do
    assert_not NotificationEmailJob.enabled?
    sub = contract!(plan: create_plan)
    notification = Notification.where(customer: sub.customer).first
    ENV["SMTP_ADDRESS"] = "mailpit"
    assert_emails(1) { NotificationEmailJob.perform_now(notification.id) }
    assert_emails(0) { NotificationEmailJob.perform_now(notification.id) }
  ensure
    ENV.delete("SMTP_ADDRESS")
  end

  test "notifications are deduplicated by event key" do
    customer = create_customer
    first = Notification.deliver!(customer:, kind: "invoice_overdue", title: "t", body: "b", dedup_key: "evt-1")
    second = Notification.deliver!(customer:, kind: "invoice_overdue", title: "t", body: "b", dedup_key: "evt-1")
    assert first
    assert_nil second
    assert_equal 1, Notification.where(dedup_key: "evt-1").count
  end

  test "a rolled-back operation leaves no notification" do
    customer = create_customer
    ActiveRecord::Base.transaction(requires_new: true) do
      Notification.deliver!(customer:, kind: "invoice_issued", title: "t", body: "b", dedup_key: "rollback-1")
      raise ActiveRecord::Rollback
    end
    assert_not Notification.exists?(dedup_key: "rollback-1")
  end

  test "overdue scan job records an audit event" do
    OverdueScanJob.perform_now("2026-05-01")
    assert AuditEvent.where(action: "billing.overdue_scan").exists?
  end
end
