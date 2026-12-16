# Optional e-mail copy of a notification. Enabled only when SMTP_ADDRESS is
# set (e.g. a local Mailpit container); no commercial SMTP is required.
class NotificationEmailJob < ApplicationJob
  queue_as :mailers

  def self.enabled? = ENV["SMTP_ADDRESS"].present?

  def perform(notification_id)
    notification = Notification.find_by(id: notification_id)
    return if notification.nil? || notification.emailed_at

    NotificationMailer.notify(notification).deliver_now
    notification.update_column(:emailed_at, Clock.now)
  end
end
