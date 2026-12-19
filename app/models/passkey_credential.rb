class PasskeyCredential < ApplicationRecord
  belongs_to :user

  # Record adding, renaming and removing passkeys, but not the sign_count /
  # last_used_at bump on every sign-in.
  has_paper_trail skip: %i[public_key], ignore: %i[sign_count last_used_at updated_at]

  validates :external_id, presence: true, uniqueness: true
  validates :public_key, :nickname, presence: true
  validates :nickname, length: { maximum: 60 }

  normalizes :nickname, with: ->(n) { n.strip }

  # Stores a credential that the WebAuthn gem has already verified.
  def self.register!(user:, webauthn_credential:, nickname:)
    user.passkey_credentials.create!(
      external_id: webauthn_credential.id,
      public_key: webauthn_credential.public_key, # already base64url-encoded COSE key
      sign_count: webauthn_credential.sign_count,
      nickname: nickname.to_s.strip.first(60).presence || I18n.t("account.passkeys.default_nickname")
    )
  end

  def record_use!(sign_count:)
    update!(sign_count:, last_used_at: Time.current)
  end
end
