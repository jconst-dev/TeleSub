module Subscriptions
  # Changes plan/pack/extras. `timing: "immediate"` swaps items today and books
  # proration adjustments for the rest of the current period (billed on the
  # next invoice). `timing: "next_cycle"` schedules the swap for the period
  # boundary with no proration.
  class Change < Base
    TIMINGS = %w[immediate next_cycle].freeze

    def initialize(subscription_id:, actor:, timing:, plan_id: nil, pack_id: nil, extra_ids: [], reason: nil, today: Clock.today)
      @subscription_id = subscription_id
      @actor = actor
      @timing = timing
      @plan_id = plan_id
      @pack_id = pack_id
      @extra_ids = extra_ids
      @reason = reason
      @today = today
    end

    def call
      raise DomainError.invalid("timing must be immediate or next_cycle", code: "invalid_timing") unless TIMINGS.include?(@timing)

      locked(@subscription_id) do |subscription|
        require_status!(subscription, "active")
        Billing.catch_up!(subscription, today: @today)
        require_status!(subscription, "active")
        if subscription.current_period_end <= @today
          raise DomainError.conflict("Billing is behind for this subscription; run billing first.", code: "billing_behind")
        end

        @timing == "immediate" ? immediate!(subscription) : schedule!(subscription)
        subscription
      end
    end

    private

    def immediate!(subscription)
      selection = CatalogSelection.resolve(plan_id: @plan_id, pack_id: @pack_id, extra_ids: @extra_ids, on: @today)
      period_start = subscription.current_period_start
      period_end = subscription.current_period_end
      removed, added = ItemSwap.call(subscription, selection, on: @today)
      # A pending next-cycle plan change would undo this one at the boundary.
      # A scheduled cancellation is a separate decision and stays.
      superseded = subscription.scheduled_change
      if superseded&.action == "schedule_change"
        superseded.update!(status: "discarded", payload: superseded.payload.merge("discard_reason" => "superseded"))
      end
      change = log!(subscription, "change", actor: @actor, effective_on: @today, reason: @reason,
                    payload: selection_payload(selection).merge(timing: "immediate"))
      Pricing.proration(removed:, added:, effective_on: @today, period_start:, period_end:).each do |adj|
        subscription.adjustments.create!(adj.merge(subscription_change: change, effective_on: @today))
      end
      AuditEvent.record!("subscription.changed", target: subscription, actor: @actor, metadata: { timing: "immediate" })
      Notify.changed(subscription, "Contrato alterado com efeito imediato; ajustes proporcionais entram na próxima fatura.", change)
    end

    def schedule!(subscription)
      effective_on = subscription.current_period_end
      selection = CatalogSelection.resolve(plan_id: @plan_id, pack_id: @pack_id, extra_ids: @extra_ids, on: effective_on)
      current_refs = subscription.open_items.map(&:catalog_ref).sort
      raise DomainError.invalid("The requested change is identical to the current contract.", code: "no_change") if current_refs == selection.lines.map(&:catalog_ref).sort

      DiscardScheduled.discard_current!(subscription, actor: @actor)
      change = log!(subscription, "schedule_change", actor: @actor, effective_on:, reason: @reason, status: "scheduled",
                    payload: { plan_id: @plan_id, pack_id: @pack_id, extra_ids: selection.extra_lines.map { |l| l.item.id },
                               preview: selection_payload(selection), recurring_cents: selection.recurring_cents })
      AuditEvent.record!("subscription.change_scheduled", target: subscription, actor: @actor, metadata: { effective_on: })
      Notify.changed(subscription, "Alteração agendada para #{I18n.l(effective_on)}.", change)
    end
  end
end
