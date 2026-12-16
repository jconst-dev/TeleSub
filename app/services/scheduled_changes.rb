# Applies an end-of-cycle change or cancellation at a period boundary. The
# caller holds the subscription lock. A scheduled change whose catalog items
# are no longer available is discarded (with a notification) instead of
# blocking billing.
module ScheduledChanges
  module_function

  def apply_due!(subscription, boundary)
    change = subscription.changes_log.reload.find { |c| c.scheduled? && c.effective_on <= boundary }
    return unless change

    case change.action
    when "schedule_cancel"
      Subscriptions::Cancel.finalize!(subscription, on: change.effective_on, reason: change.reason, actor: change.actor)
      change.update!(status: "applied", applied_at: Clock.now)
    when "schedule_change"
      apply_change!(subscription, change)
    end
  end

  # A suspended contract does not renew, so a plan change that fell due
  # during the suspension is discarded rather than applied retroactively.
  def discard_for_suspension!(change)
    change.update!(status: "discarded", payload: change.payload.merge("discard_reason" => "suspended"))
  end

  def apply_change!(subscription, change)
    payload = change.payload
    selection = CatalogSelection.resolve(plan_id: payload["plan_id"], pack_id: payload["pack_id"],
                                         extra_ids: payload["extra_ids"], on: change.effective_on)
    Subscriptions::ItemSwap.call(subscription, selection, on: change.effective_on)
    change.update!(status: "applied", applied_at: Clock.now)
    Subscriptions::Notify.changed(subscription, "Alteração agendada aplicada em #{I18n.l(change.effective_on)}.", change)
  rescue DomainError => e
    change.update!(status: "discarded", applied_at: Clock.now, payload: payload.merge("discard_reason" => e.code))
    Subscriptions::Notify.changed(subscription, "Alteração agendada não aplicada: item indisponível no catálogo.", change)
  end
end
