module Api
  module V1
    class AuthController < BaseController
      allow_unauthenticated only: %i[csrf login]
      skip_after_action :verify_authorized

      # Hash used to spend the same bcrypt time when the e-mail is unknown, so
      # response timing does not reveal which accounts exist.
      DUMMY_DIGEST = BCrypt::Password.create(SecureRandom.hex(16), cost: BCrypt::Engine.cost).freeze

      def csrf
        render json: { csrf_token: csrf_token }
      end

      def login
        email = params.require(:email).to_s.strip.downcase
        password = params.require(:password).to_s
        if LoginThrottle.blocked?(email:, ip: request.remote_ip)
          AuditEvent.record!("auth.login_throttled", actor: nil, metadata: { email_sha256: digest(email) })
          return render_error(:too_many_requests, "rate_limited", "Too many failed attempts. Try again later.")
        end

        user = User.find_by("lower(email) = ?", email)
        authenticated = user ? user.authenticate(password) : (BCrypt::Password.new(DUMMY_DIGEST) == password && false)
        unless authenticated && user.active?
          LoginThrottle.record_failure(email:, ip: request.remote_ip)
          AuditEvent.record!("auth.login_failed", actor: nil, target: user, metadata: { email_sha256: digest(email) })
          return render_error(:unauthorized, "invalid_credentials", "Invalid e-mail or password.")
        end

        LoginThrottle.reset(email:)
        start_session_for(user)
        AuditEvent.record!("auth.login", actor: user, target: user)
        render json: { user: Serialize.user(user), csrf_token: csrf_token }
      end

      def show
        render json: { user: Serialize.user(current_user), csrf_token: csrf_token,
                       session: { expires_at: Current.session.expires_at.iso8601 } }
      end

      def logout
        AuditEvent.record!("auth.logout", actor: current_user, target: current_user)
        terminate_session
        head :no_content
      end

      def change_password
        unless current_user.authenticate(params.require(:current_password).to_s)
          return render_error(:unprocessable_entity, "invalid_current_password", "Current password is incorrect.")
        end

        current_user.update!(password: params.require(:new_password).to_s, password_changed_at: Clock.now)
        current_user.revoke_all_sessions!(except: Current.session)
        AuditEvent.record!("auth.password_changed", actor: current_user, target: current_user)
        head :no_content
      end

      def sessions
        list = current_user.sessions.live.order(created_at: :desc).map do |s|
          { id: s.id, current: s.id == Current.session.id, ip_address: s.ip_address, user_agent: s.user_agent,
            created_at: s.created_at.iso8601, last_seen_at: s.last_seen_at.iso8601, expires_at: s.expires_at.iso8601 }
        end
        render json: { data: list }
      end

      def revoke_session
        target = current_user.sessions.find(params[:id])
        target.revoke!
        AuditEvent.record!("auth.session_revoked", actor: current_user, target: current_user, metadata: { session_id: target.id })
        reset_session if target.id == Current.session.id
        head :no_content
      end

      private

      def digest(email) = OpenSSL::Digest::SHA256.hexdigest(email)[0, 16]
    end
  end
end
