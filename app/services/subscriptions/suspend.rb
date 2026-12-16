module Subscriptions
  class Suspend < Base
    def initialize(subscription_id:, actor:, reason:, today: Clock.today)
      @subscription_id = subscription_id
      @actor = actor
      @reason = reason
      @today = today
    end

    def call
      locked(@subscription_id) { |subscription| self.class.suspend!(subscription, actor: @actor, reason: @reason, today: @today) }
    end

    # Suspension blocks the (simulated) service but does not change the
    # current cycle's invoice; no new cycle is generated while suspended.
    def self.suspend!(subscription, actor:, reason:, today:)
      unless subscription.active?
        raise DomainError.conflict("Only active subscriptions can be suspended.", code: "invalid_transition",
                                   details: { status: subscription.status })
      end
      raise DomainError.invalid("A reason is required.", code: "reason_required") if reason.blank?

      subscription.update!(status: "suspended", suspended_on: today, suspension_reason: reason)
      change = subscription.changes_log.create!(action: "suspend", actor:, effective_on: today, reason:, applied_at: Clock.now)
      AuditEvent.record!("subscription.suspended", target: subscription, actor:, metadata: { reason: })
      Notify.changed(subscription, "Assinatura suspensa: #{reason}.", change)
      subscription
    end
  end
end
