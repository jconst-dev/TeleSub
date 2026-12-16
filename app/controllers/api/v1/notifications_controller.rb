module Api
  module V1
    class NotificationsController < BaseController
      def index
        authorize Notification
        scope = policy_scope(Notification).order(created_at: :desc, id: :desc)
        scope = scope.unread if params[:unread] == "true"
        records, meta = paginate(scope)
        render json: { data: records.map { |n| Serialize.notification(n) }, meta: meta.merge(unread: policy_scope(Notification).unread.count) }
      end

      def read
        notification = policy_scope(Notification).find(params[:id])
        authorize notification, :update?
        notification.update!(read_at: notification.read_at || Clock.now)
        render json: Serialize.notification(notification)
      end

      def read_all
        authorize Notification, :index?
        count = policy_scope(Notification).unread.update_all(read_at: Clock.now, updated_at: Clock.now)
        render json: { updated: count }
      end
    end
  end
end
