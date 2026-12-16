module Api
  module V1
    class PaymentsController < BaseController
      def index
        authorize Payment
        scope = policy_scope(Payment).order(id: :desc)
        scope = scope.where(status: params[:status]) if Payment::STATUSES.include?(params[:status])
        scope = scope.where(invoice_id: params[:invoice_id]) if params[:invoice_id].present?
        render_page(scope, Serialize.method(:payment))
      end

      def resolve
        payment = policy_scope(Payment).find(params[:id])
        authorize payment
        idempotent("payment.resolve") do
          [ :ok, Serialize.payment(Payments::Resolve.call(payment_id: payment.id, outcome: params.require(:outcome).to_s, actor: current_user)) ]
        end
      end
    end
  end
end
