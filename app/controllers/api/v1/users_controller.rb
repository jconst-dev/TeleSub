module Api
  module V1
    # Admin management of access accounts. Admins cannot change their own role
    # or status (no self-elevation or lock-out through this endpoint).
    class UsersController < BaseController
      def index
        authorize User
        scope = policy_scope(User).order(:name)
        scope = scope.where(role: params[:role]) if User::ROLES.include?(params[:role])
        render_page(scope, Serialize.method(:user))
      end

      def show
        user = policy_scope(User).find(params[:id])
        authorize user
        render json: Serialize.user(user)
      end

      def create
        authorize User
        attrs = params.require(:user).permit(:name, :email, :role, :customer_id, :password)
        user = User.create!(attrs)
        AuditEvent.record!("user.created", target: user, metadata: { role: user.role, customer_id: user.customer_id })
        render json: Serialize.user(user), status: :created
      end

      def update
        user = policy_scope(User).find(params[:id])
        authorize user
        attrs = params.require(:user).permit(:name, :role, :status, :password)
        user.update!(attrs.merge(attrs[:password].present? ? { password_changed_at: Clock.now } : {}))
        user.revoke_all_sessions! if user.saved_change_to_role? || user.saved_change_to_status? || user.saved_change_to_password_digest?
        AuditEvent.record!("user.updated", target: user, metadata: { fields: user.saved_changes.keys - %w[updated_at password_digest password_changed_at],
                                                                     password_reset: attrs[:password].present? })
        render json: Serialize.user(user)
      end
    end
  end
end
