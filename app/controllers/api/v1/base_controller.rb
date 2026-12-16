module Api
  module V1
    class BaseController < ApplicationController
      include ActionController::Cookies
      include ActionController::RequestForgeryProtection
      include Pundit::Authorization
      include ApiErrors
      include Authentication
      include Pagination
      include Idempotent

      protect_from_forgery with: :exception
      before_action :set_request_context, prepend: true
      after_action :verify_authorized

      rate_limit to: ENV.fetch("API_RATE_LIMIT_PER_MINUTE", 600).to_i, within: 1.minute,
                 by: -> { request.remote_ip }, name: "api",
                 with: -> { render_error(:too_many_requests, "rate_limited", "Too many requests. Slow down.") }

      private

      def pundit_user = current_user

      def set_request_context
        Current.request_id = request.request_id
        Current.ip_address = request.remote_ip
        Current.user_agent = request.user_agent
        response.headers["Cache-Control"] = "no-store"
      end

      def csrf_token = form_authenticity_token

      def id_list(value)
        Array(value).reject(&:blank?)
      end
    end
  end
end
