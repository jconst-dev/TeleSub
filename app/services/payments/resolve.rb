module Payments
  # Resolves a pending simulated payment as succeeded or failed.
  class Resolve
    def self.call(...) = new(...).call

    def initialize(payment_id:, outcome:, actor:)
      @payment_id = payment_id
      @outcome = outcome
      @actor = actor
    end

    def call
      raise DomainError.invalid("outcome must be succeeded or failed", code: "invalid_outcome") unless %w[succeeded failed].include?(@outcome)

      stale_invoice = nil
      payment = Transactional.run do
        invoice_id = Payment.where(id: @payment_id).pick(:invoice_id) or raise ActiveRecord::RecordNotFound
        invoice = Invoice.lock.find(invoice_id)
        payment = invoice.payments.lock.find(@payment_id)
        raise DomainError.conflict("Payment is not pending.", code: "payment_not_pending") unless payment.pending?

        if @outcome == "succeeded" && !invoice.open?
          payment.update!(status: "failed", failure_reason: "Fatura #{invoice.status} no momento da confirmação", processed_at: Clock.now)
          AuditEvent.record!("payment.resolved", target: payment, actor: @actor, metadata: { outcome: "failed", invoice_status: invoice.status })
          stale_invoice = invoice
          next payment
        end
        self.class.settle!(invoice, payment, @outcome, actor: @actor)
        AuditEvent.record!("payment.resolved", target: payment, actor: @actor, metadata: { outcome: @outcome })
        payment
      end
      # Raised after commit so the failed outcome is persisted.
      raise DomainError.conflict("Invoice is #{stale_invoice.status}; payment marked failed.", code: "invoice_not_open") if stale_invoice

      payment
    end

    def self.settle!(invoice, payment, outcome, actor:)
      if outcome == "succeeded"
        payment.update!(status: "succeeded", processed_at: Clock.now)
        invoice.update!(status: "paid", paid_at: Clock.now)
        Notification.deliver!(customer: invoice.customer, kind: "payment_succeeded", dedup_key: "payment_succeeded:#{payment.id}",
                              title: "Pagamento simulado confirmado", data: { invoice_id: invoice.id, payment_id: payment.id },
                              body: "Fatura #{invoice.number} quitada (#{Formatting.brl(payment.amount_cents)}). Simulação, sem movimentação financeira.")
      else
        payment.update!(status: "failed", failure_reason: SimulatedProvider.failure_reason, processed_at: Clock.now)
        Notification.deliver!(customer: invoice.customer, kind: "payment_failed", dedup_key: "payment_failed:#{payment.id}",
                              title: "Pagamento simulado recusado", data: { invoice_id: invoice.id, payment_id: payment.id },
                              body: "A simulação de pagamento da fatura #{invoice.number} foi recusada.")
      end
    end
  end
end
