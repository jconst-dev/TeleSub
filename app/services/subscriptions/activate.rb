module Subscriptions
  class Activate < Base
    def initialize(subscription_id:, actor:, today: Clock.today)
      @subscription_id = subscription_id
      @actor = actor
      @today = today
    end

    def call
      locked(@subscription_id) do |subscription|
        require_status!(subscription, "pending")
        self.class.activate!(subscription, actor: @actor, today: @today)
        subscription
      end
    end

    def self.activate!(subscription, actor:, today:)
      raise DomainError.conflict("Customer is inactive.", code: "customer_inactive") unless subscription.customer.active?

      # Pending items were never billed, so their service start moves to the
      # activation date; prices stay as snapshotted.
      subscription.items.select(&:open?).each { |item| item.update!(starts_on: today) }
      subscription.update!(status: "active", anchor_on: today, activated_on: today, current_period_index: 0,
                           current_period_start: today, current_period_end: BillingCalendar.period_end(today, 0))
      change = subscription.changes_log.create!(action: "activate", actor:, effective_on: today, applied_at: Clock.now)
      Billing.issue_recurring!(subscription, index: 0, issued_on: today)
      AuditEvent.record!("subscription.activated", target: subscription, actor:)
      Notify.changed(subscription, "Assinatura ativada em #{I18n.l(today)}.", change)
    end
  end
end
