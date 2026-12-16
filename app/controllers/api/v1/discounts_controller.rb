module Api
  module V1
    class DiscountsController < BaseController
      def index
        authorize Discount
        render_page(policy_scope(Discount).order(:code), Serialize.method(:discount))
      end

      def show
        discount = policy_scope(Discount).find(params[:id])
        authorize discount
        render json: Serialize.discount(discount)
      end

      def create
        authorize Discount
        attrs = discount_params
        discount = Discount.create!(attrs.merge(created_by: current_user))
        AuditEvent.record!("discount.created", target: discount, metadata: attrs.to_h)
        render json: Serialize.discount(discount), status: :created
      end

      # Only name, end date and status can change; value and scope are fixed
      # once created so invoices already issued stay explainable.
      def update
        discount = policy_scope(Discount).find(params[:id])
        authorize discount
        discount.update!(params.require(:discount).permit(:name, :ends_on, :status))
        AuditEvent.record!("discount.updated", target: discount, metadata: discount.saved_changes.except("updated_at"))
        render json: Serialize.discount(discount)
      end

      private

      def discount_params
        attrs = params.require(:discount).permit(:code, :name, :kind, :percent_bp, :amount, :scope_type, :scope_id, :starts_on, :ends_on)
        amount = attrs.delete(:amount)
        attrs[:amount_cents] = MoneyMath.parse_cents(amount.to_s) if amount.present?
        attrs[:scope_type] ||= "all"
        attrs
      rescue ArgumentError => e
        raise DomainError.invalid(e.message, code: "invalid_amount")
      end
    end
  end
end
