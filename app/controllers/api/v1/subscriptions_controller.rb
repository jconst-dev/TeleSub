module Api
  module V1
    class SubscriptionsController < BaseController
      def index
        authorize Subscription
        scope = policy_scope(Subscription).includes(:customer, :items).order(id: :desc)
        scope = scope.where(status: params[:status]) if Subscription::STATUSES.include?(params[:status])
        scope = scope.where(customer_id: params[:customer_id]) if params[:customer_id].present?
        if params[:q].present?
          scope = scope.joins(:customer).merge(Customer.search(params[:q]))
        end
        render_page(scope, Serialize.method(:subscription_summary))
      end

      def show
        render json: Serialize.subscription(load_subscription(:show?))
      end

      def create
        authorize Subscription
        idempotent("subscription.create") do
          subscription = Subscriptions::Create.call(
            customer_id: params.require(:customer_id), actor: current_user,
            plan_id: params[:plan_id], pack_id: params[:pack_id], extra_ids: id_list(params[:extra_ids]),
            discount_code: params[:discount_code], activate: params.fetch(:activate, true).to_s != "false",
            quote_fingerprint: params[:quote_fingerprint]
          )
          [ :created, Serialize.subscription(subscription.reload) ]
        end
      end

      def activate
        sub = load_subscription(:activate?)
        idempotent("subscription.activate") do
          [ :ok, Serialize.subscription(Subscriptions::Activate.call(subscription_id: sub.id, actor: current_user).reload) ]
        end
      end

      def change
        timing = params.require(:timing).to_s
        sub = load_subscription(timing == "immediate" ? :change_immediately? : :schedule_change?)
        idempotent("subscription.change") do
          result = Subscriptions::Change.call(subscription_id: sub.id, actor: current_user, timing:,
                                              plan_id: params[:plan_id], pack_id: params[:pack_id],
                                              extra_ids: id_list(params[:extra_ids]), reason: params[:reason])
          [ :ok, Serialize.subscription(result.reload) ]
        end
      end

      def cancel
        at = params.require(:at).to_s
        sub = load_subscription(at == "now" ? :cancel_now? : :schedule_cancel?)
        idempotent("subscription.cancel") do
          result = Subscriptions::Cancel.call(subscription_id: sub.id, actor: current_user, at:, reason: params[:reason])
          [ :ok, Serialize.subscription(result.reload) ]
        end
      end

      def discard_scheduled
        sub = load_subscription(:discard_scheduled?)
        result = Subscriptions::DiscardScheduled.call(subscription_id: sub.id, actor: current_user)
        render json: Serialize.subscription(result.reload)
      end

      def suspend
        sub = load_subscription(:suspend?)
        result = Subscriptions::Suspend.call(subscription_id: sub.id, actor: current_user, reason: params[:reason])
        render json: Serialize.subscription(result.reload)
      end

      def reactivate
        sub = load_subscription(:reactivate?)
        idempotent("subscription.reactivate") do
          result = Subscriptions::Reactivate.call(subscription_id: sub.id, actor: current_user, reason: params[:reason])
          [ :ok, Serialize.subscription(result.reload) ]
        end
      end

      private

      def load_subscription(query)
        sub = policy_scope(Subscription).includes(:customer, :discount, items: [], changes_log: :actor, adjustments: []).find(params[:id])
        authorize sub, query
        sub
      end
    end
  end
end
