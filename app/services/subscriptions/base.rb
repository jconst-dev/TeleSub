module Subscriptions
  # Shared plumbing: every operation runs in a short transaction, takes the
  # subscription row lock first and re-validates state after locking.
  class Base
    def self.call(...) = new(...).call

    private

    def locked(subscription_id)
      Transactional.run do
        subscription = Subscription.lock.find(subscription_id)
        yield subscription
      end
    end

    def require_status!(subscription, *allowed)
      return if allowed.include?(subscription.status)

      raise DomainError.conflict("Operation not allowed while the subscription is #{subscription.status}.",
                                 code: "invalid_transition", details: { status: subscription.status, allowed: })
    end

    def log!(subscription, action, actor:, effective_on:, reason: nil, payload: {}, status: "applied")
      subscription.changes_log.create!(action:, actor:, effective_on:, reason:, payload:, status:,
                                       applied_at: status == "applied" ? Clock.now : nil)
    end

    def selection_payload(selection)
      {
        base: { kind: selection.base_line.kind, id: selection.base_line.item.id, name: selection.base_line.description },
        extras: selection.extra_lines.map { |l| { id: l.item.id, name: l.description } },
        redundant_extras: selection.redundant_extras
      }
    end
  end
end
