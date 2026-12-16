module Subscriptions
  # Contracts a plan or pack with extras for a customer, snapshotting prices.
  # Activation (first cycle + first invoice) happens in the same transaction
  # unless activate: false.
  class Create < Base
    def initialize(customer_id:, actor:, plan_id: nil, pack_id: nil, extra_ids: [], discount_code: nil,
                   activate: true, quote_fingerprint: nil, today: Clock.today)
      @customer_id = customer_id
      @actor = actor
      @plan_id = plan_id
      @pack_id = pack_id
      @extra_ids = extra_ids
      @discount_code = discount_code
      @activate = activate
      @quote_fingerprint = quote_fingerprint
      @today = today
    end

    def call
      Transactional.run do
        customer = Customer.lock("FOR SHARE").find(@customer_id)
        raise DomainError.conflict("Customer is inactive.", code: "customer_inactive") unless customer.active?

        quote = QuoteService.call(plan_id: @plan_id, pack_id: @pack_id, extra_ids: @extra_ids,
                                  discount_code: @discount_code, on: @today)
        if @quote_fingerprint.present? && @quote_fingerprint != quote.fingerprint
          raise DomainError.conflict("Catalog prices or composition changed since the quote. Request a new quote.",
                                     code: "quote_outdated", details: { current_fingerprint: quote.fingerprint })
        end

        selection = quote.selection
        base = selection.base_line
        subscription = Subscription.create!(
          customer:, status: "pending", discount: quote.discount, created_by: @actor,
          subscription_plan_id: base.kind == "plan" ? base.item.id : nil,
          pack_id: base.kind == "pack" ? base.item.id : nil
        )
        selection.lines.each { |line| ItemSwap.create_item!(subscription, line, starts_on: @today) }
        change = log!(subscription, "create", actor: @actor, effective_on: @today, payload: selection_payload(selection))
        AuditEvent.record!("subscription.created", target: subscription, actor: @actor,
                           metadata: { customer_id: customer.id, recurring_cents: selection.recurring_cents })
        Notify.changed(subscription, "Contrato criado.", change)

        Activate.activate!(subscription, actor: @actor, today: @today) if @activate
        subscription
      end
    end
  end
end
