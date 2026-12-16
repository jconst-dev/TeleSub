module Api
  module V1
    class CustomersController < BaseController
      def index
        authorize Customer
        scope = policy_scope(Customer).includes(:user).search(params[:q]).order(:name, :id)
        scope = scope.where(status: params[:status]) if Customer::STATUSES.include?(params[:status])
        render_page(scope, Serialize.method(:customer))
      end

      def show
        customer = find_customer
        authorize customer
        render json: Serialize.customer(customer, detail: true)
      end

      def create
        authorize Customer
        customer = Customer.create!(customer_params)
        AuditEvent.record!("customer.created", target: customer)
        render json: Serialize.customer(customer), status: :created
      end

      def update
        customer = find_customer
        authorize customer
        customer.update!(customer_params.merge(lock_version: params.require(:customer).require(:lock_version)))
        AuditEvent.record!("customer.updated", target: customer, metadata: { fields: customer.saved_changes.keys - %w[updated_at lock_version] })
        render json: Serialize.customer(customer)
      end

      # Customers with contracts or invoices are deactivated, never deleted.
      def destroy
        customer = find_customer
        authorize customer
        if customer.subscriptions.exists? || customer.invoices.exists? || customer.user.present?
          raise DomainError.conflict("Customer has contracts, invoices or an account; set status to inactive instead.",
                                     code: "customer_has_history")
        end

        customer.destroy!
        AuditEvent.record!("customer.deleted", target: customer)
        head :no_content
      end

      private

      def find_customer = policy_scope(Customer).find(params[:id])

      def customer_params
        params.require(:customer).permit(:name, :email, :age, :birth_date, :status)
      end
    end
  end
end
