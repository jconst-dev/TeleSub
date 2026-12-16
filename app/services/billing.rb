# Recurring billing. Invoices are issued in advance at the start of each
# monthly period. The caller must hold the subscription row lock; the
# (subscription_id, period_start) unique index is the final guard against a
# duplicate invoice if two workers race anyway.
module Billing
  module_function

  def settings = AppSetting.instance

  # Advances an active subscription through every period that has started by
  # `today`, issuing one invoice per period, up to the configured catch-up
  # limit. Scheduled end-of-cycle changes are applied at each boundary.
  # Returns the invoices issued.
  def catch_up!(subscription, today:, limit: settings.billing_catch_up_limit)
    issued = []
    while subscription.active? && subscription.current_period_end <= today && issued.size < limit
      boundary = subscription.current_period_end
      ScheduledChanges.apply_due!(subscription, boundary)
      break unless subscription.active?

      index = subscription.current_period_index + 1
      subscription.update!(current_period_index: index, current_period_start: boundary,
                           current_period_end: BillingCalendar.period_end(subscription.anchor_on, index))
      issued << issue_recurring!(subscription, index:, issued_on: today)
    end
    issued
  end

  def issue_recurring!(subscription, index:, issued_on:)
    period_start, period_end = BillingCalendar.period(subscription.anchor_on, index)
    recurring = subscription.items.reload.select { |i| i.starts_on <= period_start && (i.ends_on.nil? || i.ends_on > period_start) }
    issue!(subscription, kind: "recurring", index:, period_start:, period_end:, issued_on:, recurring:,
           discount: subscription.discount)
  end

  # Closing invoice for one-off adjustments still unbilled when a contract is
  # canceled. Returns nil when there is nothing to bill.
  def issue_final!(subscription, on:)
    return nil unless subscription.adjustments.unbilled.exists?

    issue!(subscription, kind: "final", index: nil, period_start: on, period_end: on + 1, issued_on: on,
           recurring: [], discount: nil, forfeit_credit: true)
  end

  def issue!(subscription, kind:, index:, period_start:, period_end:, issued_on:, recurring:, discount:, forfeit_credit: false)
    adjustments = subscription.adjustments.unbilled.order(:id).lock.to_a
    breakdown = Pricing.breakdown(recurring:, discount:, on: period_start, adjustments:)
    lines = breakdown.lines.dup
    adjustments_cents = breakdown.adjustments_cents

    # A credit larger than the amount due is never paid out: the invoice is
    # floored at zero and the remainder carries to the next invoice (or is
    # forfeited on a final invoice, since there is no next one).
    shortfall = breakdown.total_cents.negative? ? -breakdown.total_cents : 0
    if shortfall.positive?
      label = forfeit_credit ? "Saldo credor não reembolsável (demonstração)" : "Saldo credor transferido para a próxima fatura"
      lines << Pricing::Line.new(kind: "adjustment", description: label, amount_cents: shortfall, ref: nil)
      adjustments_cents += shortfall
    end
    total = breakdown.subtotal_cents - breakdown.discount_cents + adjustments_cents

    invoice = Invoice.create!(
      number: Invoice.next_number(issued_on), kind:, customer_id: subscription.customer_id, subscription:,
      period_index: index, period_start:, period_end:, issued_on:, due_on: issued_on + settings.invoice_due_days,
      status: "draft", subtotal_cents: breakdown.subtotal_cents, discount_cents: breakdown.discount_cents,
      adjustments_cents:, total_cents: total, currency: MoneyMath::CURRENCY
    )
    item_ids = recurring.index_by(&:catalog_ref)
    lines.each_with_index do |line, position|
      item = invoice.items.create!(
        kind: line.kind, description: line.description, amount_cents: line.amount_cents, position:,
        subscription_item: line.kind == "recurring" ? item_ids[line.ref] : nil,
        discount_id: line.kind == "discount" ? line.ref.last : nil
      )
      if line.ref&.first == "SubscriptionAdjustment"
        SubscriptionAdjustment.where(id: line.ref.last).update_all(invoice_id: invoice.id, invoice_item_id: item.id, updated_at: Clock.now)
      end
    end
    if shortfall.positive? && !forfeit_credit
      SubscriptionAdjustment.create!(subscription:, kind: "credit_carryover", amount_cents: -shortfall, effective_on: issued_on,
                                     description: "Saldo credor da fatura #{invoice.number}")
    end

    if total.zero?
      invoice.update!(status: "paid", paid_at: Clock.now)
    else
      invoice.update!(status: "open")
    end

    Notification.deliver!(
      customer: subscription.customer, kind: "invoice_issued", dedup_key: "invoice_issued:#{invoice.id}",
      title: "Fatura demonstrativa #{invoice.number} emitida",
      body: "Valor #{Formatting.brl(total)}, vencimento #{I18n.l(invoice.due_on)}. Documento de demonstração, sem valor de cobrança.",
      data: { invoice_id: invoice.id }
    )
    AuditEvent.record!("invoice.issued", target: invoice, metadata: { total_cents: total, kind: })
    invoice
  end
end
