class NotificationMailer < ApplicationMailer
  def notify(notification)
    @notification = notification
    mail(to: notification.customer.email, subject: "[TeleSub demo] #{notification.title}")
  end
end
