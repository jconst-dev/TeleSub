module Api
  module V1
    class QuotesController < BaseController
      def create
        authorize Subscription, :quote?
        result = QuoteService.call(plan_id: params[:plan_id], pack_id: params[:pack_id], extra_ids: id_list(params[:extra_ids]),
                                   discount_code: current_user.staff? ? params[:discount_code] : nil)
        render json: Serialize.quote(result)
      end
    end
  end
end
