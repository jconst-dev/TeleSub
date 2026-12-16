class ReportPdf < PdfBase
  def initialize(summary)
    @summary = summary
    super()
  end

  def title = "Relatório gerencial #{@summary[:from]} a #{@summary[:to]}"

  private

  def body
    s = @summary
    table([
      [ "Indicador", "Valor" ],
      [ "MRR em #{s[:reference_date]}", brl(s[:mrr_cents]) ],
      [ "Contratos ativos", s[:active_contracts].to_s ],
      [ "Ticket médio", brl(s[:average_ticket_cents]) ],
      [ "Recebido (simulado) no período", brl(s[:received_cents]) ],
      [ "Churn no período", "#{format('%.2f', s[:churn][:rate_bp] / 100.0)}% (#{s[:churn][:canceled]}/#{s[:churn][:starting_base]})" ],
      [ "Faturas vencidas", "#{s[:delinquency][:overdue_invoices]} (#{brl(s[:delinquency][:overdue_cents])})" ]
    ])
    @pdf.move_down 14
    @pdf.text "Faturas por situação", style: :bold
    table([ [ "Situação", "Quantidade", "Total" ] ] + s[:invoices_by_status].map { |r| [ I18n.t("invoice_status.#{r[:status]}"), r[:count].to_s, brl(r[:total_cents]) ] })
    @pdf.move_down 14
    @pdf.text "Produtos mais contratados", style: :bold
    table([ [ "Produto", "Tipo", "Contratos" ] ] + s[:top_products].map { |r| [ r[:name], r[:kind], r[:active_contracts].to_s ] })
  end
end
