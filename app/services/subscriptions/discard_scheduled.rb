module Subscriptions
  class DiscardScheduled < Base
    def initialize(subscription_id:, actor:, today: Clock.today)
      @subscription_id = subscription_id
      @actor = actor
      @today = today
    end

    def call
      locked(@subscription_id) do |subscription|
        discarded = self.class.discard_current!(subscription, actor: @actor)
        raise DomainError.conflict("There is no scheduled change.", code: "nothing_scheduled") unless discarded

        log!(subscription, "discard_scheduled", actor: @actor, effective_on: @today, payload: { discarded_change_id: discarded.id })
        AuditEvent.record!("subscription.scheduled_discarded", target: subscription, actor: @actor)
        subscription
      end
    end

    def self.discard_current!(subscription, actor:)
      change = subscription.changes_log.reload.find(&:scheduled?)
      change&.update!(status: "discarded")
      change
    end
  end
end
