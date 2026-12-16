module Api
  module V1
    # Plans, packs and services share one controller; the route sets `kind`.
    class CatalogController < BaseController
      def index
        authorize model, policy_class: CatalogPolicy
        scope = CatalogPolicy::Scope.new(current_user, model).resolve.includes(:price_versions).search(params[:q]).order(:name)
        scope = scope.where(status: params[:status]) if CatalogItem::STATUSES.include?(params[:status])
        scope = scope.where(category: params[:category]) if model == AdditionalService && AdditionalService::CATEGORIES.include?(params[:category])
        scope = scope.includes(pack_versions: :additional_services) if model == Pack
        render_page(scope, Serialize.method(:catalog_item))
      end

      def show
        item = find_item
        authorize item, policy_class: CatalogPolicy
        render json: Serialize.catalog_item(item, detail: true)
      end

      def create
        authorize model, policy_class: CatalogPolicy
        price_cents = MoneyMath.parse_cents(params.require(:price).to_s)
        item = Catalog::Admin.create!(model, attributes: item_params, price_cents:, actor: current_user,
                                      service_ids: model == Pack ? id_list(params[:service_ids]) : nil)
        render json: Serialize.catalog_item(item.reload, detail: true), status: :created
      rescue ArgumentError => e
        raise DomainError.invalid(e.message, code: "invalid_price")
      end

      def update
        item = find_item
        authorize item, policy_class: CatalogPolicy
        Catalog::Admin.update!(item, attributes: item_params.merge(lock_version: params.require(kind_key).require(:lock_version)), actor: current_user)
        render json: Serialize.catalog_item(item.reload, detail: true)
      end

      def destroy
        item = find_item
        authorize item, policy_class: CatalogPolicy
        Catalog::Admin.destroy!(item, actor: current_user)
        head :no_content
      end

      def archive = set_status("archived")
      def restore = set_status("active")

      def publish_price
        item = find_item
        authorize item, :publish_price?, policy_class: CatalogPolicy
        Catalog::Admin.publish_price!(item, amount_cents: MoneyMath.parse_cents(params.require(:price).to_s),
                                            starts_on: date_param(:starts_on) || Clock.today, actor: current_user)
        render json: Serialize.catalog_item(item.reload, detail: true), status: :created
      rescue ArgumentError => e
        raise DomainError.invalid(e.message, code: "invalid_price")
      end

      def publish_composition
        item = find_item
        raise ActiveRecord::RecordNotFound unless item.is_a?(Pack)

        authorize item, :publish_composition?, policy_class: CatalogPolicy
        Catalog::Admin.publish_composition!(item, service_ids: id_list(params[:service_ids]),
                                                  starts_on: date_param(:starts_on) || Clock.today, actor: current_user)
        render json: Serialize.catalog_item(item.reload, detail: true), status: :created
      end

      private

      def kind = params.fetch(:kind)
      def model = { "plans" => SubscriptionPlan, "packs" => Pack, "services" => AdditionalService }.fetch(kind)
      def kind_key = { "plans" => :plan, "packs" => :pack, "services" => :service }.fetch(kind)

      def find_item
        item = model.find(params[:id])
        raise ActiveRecord::RecordNotFound unless current_user.staff? || item.active?

        item
      end

      def item_params
        permitted = %i[name description]
        permitted << :category if model == AdditionalService
        params.require(kind_key).permit(*permitted).to_h.symbolize_keys
      end

      def set_status(status)
        item = find_item
        authorize item, (status == "archived" ? :archive? : :restore?), policy_class: CatalogPolicy
        Catalog::Admin.set_status!(item, status:, actor: current_user)
        render json: Serialize.catalog_item(item.reload, detail: true)
      end
    end
  end
end
