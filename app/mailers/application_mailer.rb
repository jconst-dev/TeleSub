class ApplicationMailer < ActionMailer::Base
  default from: ENV.fetch("MAIL_FROM", "TeleSub Demo <no-reply@telesub.invalid>")
  layout "mailer"
end
