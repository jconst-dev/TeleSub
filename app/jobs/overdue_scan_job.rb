class OverdueScanJob < ApplicationJob
  queue_as :billing

  def perform(today = nil)
    result = Invoices::OverdueScan.call(today: today ? Date.parse(today.to_s) : Clock.today)
    AuditEvent.record!("billing.overdue_scan", actor: nil, metadata: result)
    result
  end
end
