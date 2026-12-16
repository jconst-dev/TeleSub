module Subscriptions
  # Reactivation requires no overdue invoice on the contract. If the suspension
  # outlasted the billed period, the period containing today is charged pro
  # rata (as an adjustment) and regular billing resumes at its end.
  class Reactivate < Base
    def initialize(subscription_id:, actor:, reason: nil, today: Clock.today)
      @subscription_id = subscription_id
      @actor = actor
      @reason = reason
      @today = today
    end

    def call
      locked(@subscription_id) do |subscription|
        require_status!(subscription, "suspended")
        overdue = subscription.invoices.overdue(@today).count
        if overdue.positive?
          raise DomainError.conflict("Settle overdue invoices before reactivating.", code: "overdue_invoices",
                                     details: { overdue_count: overdue })
        end

        settle_due_change!(subscription)
        subscription.update!(status: "active", suspended_on: nil, suspension_reason: nil)
        change = log!(subscription, "reactivate", actor: @actor, effective_on: @today, reason: @reason)
        resume_billing!(subscription, change) if subscription.current_period_end <= @today
        AuditEvent.record!("subscription.reactivated", target: subscription, actor: @actor)
        Notify.changed(subscription, "Assinatura reativada.", change)
        subscription
      end
    end

    private

    # A change scheduled for a date already passed during the suspension: a
    # cancellation is still owed (the daily run applies it), a plan change is
    # discarded, exactly as the billing run does for suspended contracts.
    def settle_due_change!(subscription)
      due = subscription.scheduled_change
      return unless due && due.effective_on <= @today

      if due.action == "schedule_cancel"
        raise DomainError.conflict("A cancellation scheduled for #{due.effective_on.iso8601} is already due.",
                                   code: "cancellation_due", details: { effective_on: due.effective_on.iso8601 })
      end
      ScheduledChanges.discard_for_suspension!(due)
    end

    def resume_billing!(subscription, change)
      index = BillingCalendar.index_for(subscription.anchor_on, @today)
      period_start, period_end = BillingCalendar.period(subscription.anchor_on, index)
      subscription.update!(current_period_index: index, current_period_start: period_start, current_period_end: period_end)
      Pricing.proration(removed: [], added: subscription.open_items, effective_on: @today, period_start:, period_end:).each do |adj|
        subscription.adjustments.create!(adj.merge(subscription_change: change, effective_on: @today))
      end
    end
  end
end
