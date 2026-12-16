module Subscriptions
  # Immediate cancellation (`at: "now"`) or scheduled for the end of the
  # current period (`at: "period_end"`). Canceled is terminal; history,
  # invoices and items are kept. Unbilled adjustments go to a final invoice.
  class Cancel < Base
    def initialize(subscription_id:, actor:, at:, reason:, today: Clock.today)
      @subscription_id = subscription_id
      @actor = actor
      @at = at
      @reason = reason
      @today = today
    end

    def call
      raise DomainError.invalid("at must be now or period_end", code: "invalid_timing") unless %w[now period_end].include?(@at)
      raise DomainError.invalid("A reason is required.", code: "reason_required") if @reason.blank?

      locked(@subscription_id) do |subscription|
        require_status!(subscription, "pending", "active", "suspended")
        Billing.catch_up!(subscription, today: @today) if subscription.active?
        next subscription if subscription.canceled? # a scheduled cancel applied during catch-up

        # A suspended contract's period stops advancing; if it already ended,
        # "end of period" means today rather than a date in the past.
        period_over = subscription.suspended? && subscription.current_period_end <= @today
        if @at == "now" || subscription.pending? || period_over
          DiscardScheduled.discard_current!(subscription, actor: @actor)
          change = self.class.finalize!(subscription, on: @today, reason: @reason, actor: @actor)
          Notify.changed(subscription, "Assinatura cancelada em #{I18n.l(@today)}.", change)
        else
          DiscardScheduled.discard_current!(subscription, actor: @actor)
          effective_on = subscription.current_period_end
          change = log!(subscription, "schedule_cancel", actor: @actor, effective_on:, reason: @reason, status: "scheduled")
          AuditEvent.record!("subscription.cancel_scheduled", target: subscription, actor: @actor, metadata: { effective_on: })
          Notify.changed(subscription, "Cancelamento agendado para #{I18n.l(effective_on)}.", change)
        end
        subscription
      end
    end

    def self.finalize!(subscription, on:, reason:, actor:)
      subscription.items.select(&:open?).each { |item| item.update!(ends_on: [ on, item.starts_on ].max) }
      subscription.update!(status: "canceled", canceled_on: on, cancellation_reason: reason, suspended_on: nil)
      change = subscription.changes_log.create!(action: "cancel", actor:, effective_on: on, reason:, applied_at: Clock.now)
      Billing.issue_final!(subscription, on:)
      AuditEvent.record!("subscription.canceled", target: subscription, actor:, metadata: { reason: })
      change
    end
  end
end
