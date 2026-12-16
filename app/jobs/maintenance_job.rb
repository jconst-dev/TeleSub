# Retention: idempotency records older than 24 h and sessions expired or
# revoked more than 7 days ago are deleted.
class MaintenanceJob < ApplicationJob
  queue_as :default

  def perform
    idempotency = IdempotencyRecord.expired.delete_all
    sessions = Session.where("expires_at < :cutoff OR revoked_at < :cutoff", cutoff: Clock.now - 7.days).delete_all
    { idempotency:, sessions: }
  end
end
