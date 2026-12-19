class ApplicationMailer < ActionMailer::Base
  # MAIL_FROM is required in production; the fallback is for development.
  default from: -> { ENV["MAIL_FROM"].presence || email_address_with_name("no-reply@localhost", Rails.configuration.x.site_name) }
  helper :application
  layout "mailer"
end
