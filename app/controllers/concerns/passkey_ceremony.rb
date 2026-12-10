# Shared parameter handling for the WebAuthn registration and
# authentication ceremonies (see passkey_controller.js for the client side).
module PasskeyCeremony
  extend ActiveSupport::Concern

  # Errors the webauthn gem raises for a forged, replayed or malformed
  # credential. They all end the ceremony with a generic failure.
  PASSKEY_INPUT_ERRORS = [
    WebAuthn::Error, COSE::Error, CBOR::UnpackError, CBOR::TypeError, EOFError,
    ArgumentError, KeyError, TypeError, EncodingError
  ].freeze

  private
    def credential_params
      params.expect(credential: [
        :id, :rawId, :type, :authenticatorAttachment,
        { clientExtensionResults: {} },
        { response: [ :clientDataJSON, :attestationObject, :authenticatorData, :signature, :userHandle, { transports: [] } ] }
      ]).to_h
    end
end
