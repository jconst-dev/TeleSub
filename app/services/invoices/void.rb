module Invoices
  # Voids an open, unpaid invoice (authorized correction). One-off adjustments
  # it carried are released and billed on the next invoice; the recurring
  # period itself is not re-billed. A canceled contract has no next invoice,
  # so its adjustments stay with the void invoice (written off, and audited)
  # instead of being left unbilled forever.
  class Void
    def self.call(...) = new(...).call

    def initialize(invoice_id:, actor:, reason:)
      @invoice_id = invoice_id
      @actor = actor
      @reason = reason
    end

    def call
      raise DomainError.invalid("A reason is required.", code: "reason_required") if @reason.blank?

      Transactional.run do
        invoice = Invoice.lock.find(@invoice_id)
        raise DomainError.conflict("Paid invoices cannot be voided.", code: "invoice_paid") if invoice.paid?
        raise DomainError.conflict("Invoice is already void.", code: "invoice_void") if invoice.void?
        raise DomainError.conflict("Invoice is not issued.", code: "invoice_not_open") unless invoice.open?
        raise DomainError.conflict("A simulated payment is pending.", code: "payment_pending") if invoice.payments.any?(&:pending?)

        invoice.update!(status: "void", voided_at: Clock.now, void_reason: @reason, voided_by: @actor)
        adjustments = SubscriptionAdjustment.where(invoice_id: invoice.id)
        if invoice.subscription.canceled?
          metadata = { reason: @reason, adjustments_written_off: adjustments.count }
        else
          metadata = { reason: @reason, adjustments_released: adjustments.update_all(invoice_id: nil, invoice_item_id: nil, updated_at: Clock.now) }
        end
        AuditEvent.record!("invoice.voided", target: invoice, actor: @actor, metadata:)
        invoice
      end
    end
  end
end
