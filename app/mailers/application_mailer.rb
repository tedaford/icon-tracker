class ApplicationMailer < ActionMailer::Base
  default from: -> { ENV.fetch("MAIL_FROM", "Icon Tracker <no-reply@localhost>") }
  layout "mailer"
end
