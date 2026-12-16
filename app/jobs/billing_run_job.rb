# Billing sweep. Safe to run concurrently or repeatedly: each
# subscription is processed under its row lock, and the per-cycle unique index
# prevents duplicate invoices. Missed days are recovered up to the catch-up
# limit per run; failures are reported in an audit event, not swallowed.
#
# Contracts locked by another run (or by a request) are skipped on the first
# pass (SKIP LOCKED), so parallel runs split the work instead of queueing on
# the same rows; the skipped ones get a final pass with a blocking lock.
#
# Recovery: the scheduler runs this every hour (config/recurring.yml). A run
# that dies mid-way (worker killed, host restart) is failed by Solid Queue
# once the process is pruned, and the next hourly run finishes the remaining
# contracts; already billed periods are skipped. At most one run executes at
# a time; a run enqueued while another is in progress is discarded.
class BillingRunJob < ApplicationJob
  queue_as :billing
  limits_concurrency to: 1, key: "billing_run", duration: 1.hour, on_conflict: :discard
  BATCH_SIZE = 200

  def perform(today = nil)
    today = today ? Date.parse(today.to_s) : Clock.today
    stats = { processed: 0, invoices: 0, failures: [] }

    skipped = []
    Subscription.where(status: "active").where("current_period_end <= ?", today).in_batches(of: BATCH_SIZE) do |batch|
      batch.pluck(:id).each { |id| skipped << id unless process(id, today, stats, skip_locked: true) }
    end
    skipped.each { |id| process(id, today, stats) }
    apply_due_for_suspended(today, stats)

    AuditEvent.record!("billing.run", actor: nil, metadata: stats.merge(date: today.iso8601, failures: stats[:failures].first(50)))
    Rails.logger.info("billing.run #{stats.except(:failures).merge(failure_count: stats[:failures].size).to_json}")
    stats
  end

  private

  # Returns false when the contract was skipped because another transaction
  # holds its lock (first pass only).
  def process(id, today, stats, skip_locked: false)
    locked = false
    Transactional.run do
      subscription = skip_locked ? Subscription.lock("FOR UPDATE SKIP LOCKED").find_by(id:) : Subscription.lock.find(id)
      next unless subscription

      locked = true
      stats[:invoices] += Billing.catch_up!(subscription, today:).size
    end
    return false unless locked

    stats[:processed] += 1
    true
  rescue StandardError => e
    raise if e.is_a?(ActiveRecord::ConnectionNotEstablished)

    stats[:failures] << { subscription_id: id, error: e.class.name, message: e.message.truncate(200) }
    Rails.logger.error("billing.failure subscription=#{id} #{e.class}: #{e.message}")
    true # handled: reported once, not retried in the second pass
  end

  # Suspended contracts do not renew, but a scheduled cancellation still takes
  # effect on its date; a scheduled plan change is discarded.
  def apply_due_for_suspended(today, stats)
    SubscriptionChange.where(status: "scheduled").where("effective_on <= ?", today)
                      .joins(:subscription).where(subscriptions: { status: "suspended" }).pluck(:subscription_id).each do |id|
      Transactional.run do
        subscription = Subscription.lock.find(id)
        change = subscription.scheduled_change
        next unless subscription.suspended? && change && change.effective_on <= today

        if change.action == "schedule_cancel"
          Subscriptions::Cancel.finalize!(subscription, on: change.effective_on, reason: change.reason, actor: change.actor)
          change.update!(status: "applied", applied_at: Clock.now)
        else
          ScheduledChanges.discard_for_suspension!(change)
        end
      end
    rescue StandardError => e
      stats[:failures] << { subscription_id: id, error: e.class.name, message: e.message.truncate(200) }
    end
  end
end
