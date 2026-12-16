# Invoice PDF built strictly from the persisted invoice and its lines, never
# from current catalog prices.
class InvoicePdf < PdfBase
  def initialize(invoice)
    @invoice = invoice
    super()
  end

  def title = "Fatura demonstrativa #{@invoice.number}"

  private

  def body
    inv = @invoice
    @pdf.text "Cliente: #{inv.customer.name} (##{inv.customer.id})", size: 10
    @pdf.text "Contrato: ##{inv.subscription_id}", size: 10
    @pdf.text "Período: #{I18n.l(inv.period_start)} a #{I18n.l(inv.period_end - 1)}", size: 10 if inv.kind == "recurring"
    @pdf.text "Emissão: #{I18n.l(inv.issued_on)}   Vencimento: #{I18n.l(inv.due_on)}", size: 10
    @pdf.text "Situação: #{I18n.t("invoice_status.#{inv.display_status}")}", size: 10, style: :bold
    @pdf.move_down 12
    rows = [ [ "Descrição", "Valor" ] ] + inv.items.map { |i| [ i.description, brl(i.amount_cents) ] }
    rows << [ "Total", brl(inv.total_cents) ]
    table(rows, column_widths: { 1 => 110 }) { |t| t.column(1).align = :right }
    @pdf.move_down 16
    if inv.payments.any?
      @pdf.text "Pagamentos simulados", style: :bold, size: 11
      inv.payments.each do |p|
        @pdf.text "#{p.reference} — #{I18n.t("payment_status.#{p.status}")} — #{brl(p.amount_cents)}", size: 9
      end
    end
  end
end
