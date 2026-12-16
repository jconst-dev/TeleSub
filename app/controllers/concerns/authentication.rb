# Cookie session authentication. The encrypted, HttpOnly Rails session cookie
# carries only an opaque token; the server-side Session row (digest) is the
# source of truth, so sessions can be revoked and expire independently.
module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :resume_session
    before_action :require_authentication
  end

  class_methods do
    def allow_unauthenticated(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private

  def current_user = Current.user

  def resume_session
    Current.session = Session.find_live(session[:auth_token])
    Current.session&.touch_seen!
  end

  def require_authentication
    return if Current.user

    render json: { error: { code: "unauthenticated", message: "Sign in required.", details: {}, request_id: request.request_id } },
           status: :unauthorized
  end

  def start_session_for(user)
    reset_session
    record, token = Session.start!(user:, ip_address: request.remote_ip, user_agent: request.user_agent)
    session[:auth_token] = token
    Current.session = record
    user.update_column(:last_login_at, Clock.now)
  end

  def terminate_session
    Current.session&.revoke!
    reset_session
    Current.session = nil
  end
end
