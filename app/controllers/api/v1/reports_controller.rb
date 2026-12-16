module Api
  module V1
    class ReportsController < BaseController
      def summary
        authorize :admin, :reports?
        render json: AnalyticsQuery.new.summary(**range)
      end

      def export
        authorize :admin, :reports?
        case params.require(:report)
        when "summary"
          summary = AnalyticsQuery.new.summary(**range)
          if params[:format_type] == "pdf"
            send_data ReportPdf.new(summary).render, filename: "relatorio-#{summary[:from]}-#{summary[:to]}.pdf", type: "application/pdf"
          else
            send_data summary_csv(summary), filename: "relatorio-#{summary[:from]}-#{summary[:to]}.csv", type: "text/csv; charset=utf-8"
          end
        when "invoices"
          send_data invoices_csv, filename: "faturas-#{range[:from]}-#{range[:to]}.csv", type: "text/csv; charset=utf-8"
        else
          raise DomainError.invalid("Unknown report.", code: "unknown_report")
        end
        AuditEvent.record!("report.exported", metadata: { report: params[:report], format: params[:format_type] || "csv" }.merge(range.transform_values(&:iso8601)))
      end

      private

      def range
        @range ||= begin
          to = date_param(:to) || Clock.today
          { from: date_param(:from) || to.beginning_of_month, to: }
        end
      end

      def summary_csv(s)
        CsvExport.generate(%w[indicador valor_centavos detalhe], [
          [ "mrr", s[:mrr_cents], s[:reference_date] ],
          [ "contratos_ativos", s[:active_contracts], nil ],
          [ "ticket_medio", s[:average_ticket_cents], nil ],
          [ "recebido_simulado", s[:received_cents], "#{s[:from]}..#{s[:to]}" ],
          [ "churn_bp", s[:churn][:rate_bp], "#{s[:churn][:canceled]}/#{s[:churn][:starting_base]}" ],
          [ "faturas_vencidas", s[:delinquency][:overdue_cents], s[:delinquency][:overdue_invoices] ]
        ])
      end

      # Deliberately excludes customer names and e-mails (data minimization).
      def invoices_csv
        from, to = range.values_at(:from, :to)
        raise DomainError.invalid("Range is limited to #{AnalyticsQuery::MAX_RANGE_DAYS} days.", code: "invalid_range") if (to - from).to_i > AnalyticsQuery::MAX_RANGE_DAYS

        scope = Invoice.where(issued_on: from..to).order(:issued_on, :id)
        count = scope.count
        raise DomainError.invalid("Export limited to #{CsvExport::MAX_ROWS} rows; narrow the range.", code: "export_too_large") if count > CsvExport::MAX_ROWS

        rows = scope.pluck(:number, :customer_id, :subscription_id, :kind, :period_start, :period_end, :issued_on, :due_on, :status, :total_cents)
                    .map { |r| r[0..7] + [ r[8] == "open" && r[7] < Clock.today ? "overdue" : r[8], r[9] ] }
        CsvExport.generate(%w[numero cliente_id contrato_id tipo inicio_periodo fim_periodo emissao vencimento situacao total_centavos], rows)
      end
    end
  end
end
