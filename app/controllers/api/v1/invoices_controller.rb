module Api
  module V1
    class InvoicesController < BaseController
      def index
        authorize Invoice
        scope = policy_scope(Invoice).order(issued_on: :desc, id: :desc)
        case params[:status]
        when "overdue" then scope = scope.overdue
        when *Invoice::STATUSES then scope = scope.where(status: params[:status])
        end
        scope = scope.where(customer_id: params[:customer_id]) if params[:customer_id].present?
        scope = scope.where(subscription_id: params[:subscription_id]) if params[:subscription_id].present?
        scope = scope.where(issued_on: date_param(:from)..) if params[:from].present?
        scope = scope.where(issued_on: ..date_param(:to)) if params[:to].present?
        render_page(scope, Serialize.method(:invoice))
      end

      def show
        invoice = load_invoice(:show?)
        render json: Serialize.invoice(invoice, detail: true)
      end

      # Demonstration PDF rendered from the persisted invoice lines.
      def pdf
        invoice = load_invoice(:pdf?)
        send_data InvoicePdf.new(invoice).render, filename: "fatura-demonstrativa-#{invoice.number}.pdf",
                                                  type: "application/pdf", disposition: "attachment"
      end

      def pay
        invoice = load_invoice(:pay?)
        idempotent("invoice.pay") do
          payment = Payments::Simulate.call(invoice_id: invoice.id, actor: current_user, outcome: params.require(:outcome).to_s,
                                            amount_cents: Integer(params.require(:amount_cents).to_s, 10))
          [ :created, Serialize.payment(payment) ]
        end
      rescue ArgumentError
        raise DomainError.invalid("amount_cents must be an integer.", code: "invalid_amount")
      end

      def void
        invoice = load_invoice(:void?)
        Invoices::Void.call(invoice_id: invoice.id, actor: current_user, reason: params[:reason])
        render json: Serialize.invoice(invoice.reload, detail: true)
      end

      # Manual billing run (admin). The sweep is queued, not run in the
      # request: it can take minutes, and running it inside the idempotency
      # transaction would hold every contract lock until it finished. The job
      # row commits together with the idempotency record, so a replay never
      # queues a second run.
      def run_billing
        authorize Invoice, :run_billing?
        idempotent("billing.run") do
          job = BillingRunJob.perform_later
          [ :accepted, { status: "enqueued", job_id: job.job_id } ]
        end
      end

      private

      def load_invoice(query)
        invoice = policy_scope(Invoice).includes(:customer, :items, :payments).find(params[:id])
        authorize invoice, query
        invoice
      end
    end
  end
end
