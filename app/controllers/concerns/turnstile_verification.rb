require "net/http"

# Optional Cloudflare Turnstile check for public forms. Enabled only when
# both TURNSTILE_SITE_KEY and TURNSTILE_SECRET_KEY are set; otherwise every
# request passes. When enabled it fails closed: a missing token, a network
# error or an unexpected reply all count as a failed check.
module TurnstileVerification
  extend ActiveSupport::Concern

  ORIGIN = "https://challenges.cloudflare.com".freeze
  VERIFY_URL = URI("#{ORIGIN}/turnstile/v0/siteverify").freeze
  RESPONSE_PARAM = "cf-turnstile-response".freeze

  def self.site_key = ENV["TURNSTILE_SITE_KEY"].presence
  def self.secret_key = ENV["TURNSTILE_SECRET_KEY"].presence
  def self.enabled? = site_key.present? && secret_key.present?

  # Swappable in tests: any object responding to call(token:, remote_ip:).
  mattr_accessor :verifier, default: ->(token:, remote_ip:) { TurnstileVerification.siteverify(token:, remote_ip:) }

  def self.siteverify(token:, remote_ip:)
    response = Net::HTTP.start(VERIFY_URL.host, VERIFY_URL.port, use_ssl: true, open_timeout: 5, read_timeout: 5) do |http|
      http.post(VERIFY_URL.path,
        URI.encode_www_form(secret: secret_key, response: token, remoteip: remote_ip),
        "Content-Type" => "application/x-www-form-urlencoded")
    end
    response.is_a?(Net::HTTPSuccess) && JSON.parse(response.body)["success"] == true
  rescue StandardError => error
    Rails.logger.warn("Turnstile verification failed: #{error.class}: #{error.message}")
    false
  end

  private

  def turnstile_passed?
    return true unless TurnstileVerification.enabled?

    token = params[RESPONSE_PARAM].to_s
    return false if token.blank? || token.length > 2048

    TurnstileVerification.verifier.call(token:, remote_ip: request.remote_ip)
  end
end
