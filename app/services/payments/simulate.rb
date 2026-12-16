module Payments
  # Records a simulated full payment for an open invoice. The invoice row lock
  # serializes payment against voiding and concurrent payments; the partial
  # unique index on succeeded payments is the last line of defense.
  class Simulate
    def self.call(...) = new(...).call

    def initialize(invoice_id:, outcome:, amount_cents:, actor:)
      @invoice_id = invoice_id
      @outcome = outcome
      @amount_cents = amount_cents
      @actor = actor
    end

    def call
      unless SimulatedProvider::OUTCOMES.include?(@outcome)
        raise DomainError.invalid("outcome must be one of #{SimulatedProvider::OUTCOMES.join(', ')}", code: "invalid_outcome")
      end

      Transactional.run do
        invoice = Invoice.lock.find(@invoice_id)
        raise DomainError.conflict("Invoice is void.", code: "invoice_void") if invoice.void?
        raise DomainError.conflict("Invoice is already paid.", code: "invoice_paid") if invoice.paid?
        raise DomainError.conflict("Invoice is not issued.", code: "invoice_not_open") unless invoice.open?
        unless @amount_cents == invoice.total_cents
          raise DomainError.invalid("Amount must equal the invoice total (full payment only).", code: "amount_mismatch",
                                    details: { expected_cents: invoice.total_cents })
        end
        if invoice.payments.any?(&:pending?)
          raise DomainError.conflict("A simulated payment is already pending for this invoice.", code: "payment_pending")
        end

        payment = invoice.payments.create!(status: "pending", amount_cents: @amount_cents, currency: invoice.currency,
                                           reference: SimulatedProvider.reference, actor: @actor)
        Resolve.settle!(invoice, payment, @outcome, actor: @actor) unless @outcome == "pending"
        AuditEvent.record!("payment.simulated", target: payment, actor: @actor,
                           metadata: { invoice_id: invoice.id, outcome: @outcome, amount_cents: @amount_cents })
        payment
      end
    end
  end
end
