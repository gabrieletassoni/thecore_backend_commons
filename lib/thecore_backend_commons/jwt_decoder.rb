require "jwt"

module ThecoreBackendCommons
  # JWT decoder extension point (Optional integration kind B, thecore ADR 0014): how the WebSocket
  # connection (CableConnectionConcern) verifies a JWT. A downstream ATOM that issues the tokens
  # registers its own decoder at boot, so the WebSocket shares its key rotation and single-session
  # checks; model_driven_api does, with its JsonWebToken:
  #
  #   ThecoreBackendCommons.jwt_decoder = ->(token) { JsonWebToken.decode(token) }
  #
  # Contract: a callable taking the token string and returning the verified payload (a Hash, read
  # as `payload[:user_id]` with indifferent access), or raising for a token it refuses. The default
  # verifies the HS256 signature with Rails.application.secret_key_base (credentials,
  # SECRET_KEY_BASE, or development's generated tmp/local_secret.txt: BC-013) and requires an `exp`
  # claim in the future: a token that never expires is refused (BC-012, #18).
  module JwtDecoder
    DEFAULT = lambda do |token|
      ::JWT.decode(token, ::Rails.application.secret_key_base, true, algorithm: "HS256", required_claims: ["exp"])[0]
    end
  end

  mattr_accessor :jwt_decoder, default: JwtDecoder::DEFAULT

  # The verified payload of +token+ through the registered decoder, with indifferent access; nil for
  # any invalid, forged, expired or refused token.
  def self.decode_jwt(token)
    payload = jwt_decoder.call(token)
    payload.is_a?(Hash) ? ::HashWithIndifferentAccess.new(payload) : nil
  rescue StandardError
    nil
  end
end
