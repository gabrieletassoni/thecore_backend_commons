require 'active_support/concern'

module CableConnectionConcern
  extend ActiveSupport::Concern

  # Three dot-separated base64url parts (the signature may be empty): header.payload.signature.
  JWT_SHAPE = /\A[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*\z/

  included do
    identified_by :current_user
  end

  def connect
    self.current_user = find_verified_user
  end

  protected

  def find_verified_user
    # An already-authenticated Devise/Warden session (e.g. RailsAdmin in the browser) is
    # trusted, before looking at any token. Devise throws :warden when it refuses the session's
    # user (a locked one): outside the Warden middleware nobody catches it, so catch it here.
    warden_user = catch(:warden) { env["warden"]&.user }
    return active_or_reject(warden_user) if warden_user.is_a?(User)

    # Looks for a token in the query parameters, or in the "Authorization" header.
    m = request.query_parameters["token"].presence ||
        request.headers["Authorization"].to_s.split(" ").second&.strip
    return reject_unauthorized_connection if m.blank?

    # Machine-to-machine token (bcrypt-compared against each user's stored token). Guarded by a
    # column check so this generic gem also works in a host without m2m tokens (and so its own
    # dummy app, whose users table has no such column, doesn't abort the transaction). A token
    # shaped like a JWT is never an m2m token: it skips the scan (BC-011, #19).
    if !jwt_shaped?(m) && User.column_names.include?("encrypted_access_token")
      m2m_user = find_m2m_user(m)
      return active_or_reject(m2m_user) if m2m_user
    end

    # JWT: the signature MUST be verified, exactly like every REST request. Decoding with the
    # verification disabled (the previous behaviour) let a forged token carrying an arbitrary
    # user_id authenticate as any user over the WebSocket. The decoder is the registered one
    # (ThecoreBackendCommons.jwt_decoder: model_driven_api's when loaded, else HS256 verify).
    body = ThecoreBackendCommons.decode_jwt(m)
    jwt_user = User.find_by(id: body[:user_id]) if body && body[:user_id]
    return active_or_reject(jwt_user) if jwt_user

    # Neither a valid m2m nor a valid JWT token: refuse the connection.
    reject_unauthorized_connection
  end

  def jwt_shaped?(token)
    CableConnectionConcern::JWT_SHAPE.match?(token)
  end

  # The user whose bcrypt digest matches +token+. A digest that is not a valid bcrypt hash skips
  # only that user (BC-009, #19): before 3.19.0 it ended the scan, hiding every user after it.
  def find_m2m_user(token)
    User.where.not(encrypted_access_token: nil).find_each.find do |user|
      BCrypt::Password.new(user.encrypted_access_token) == token
    rescue BCrypt::Errors::InvalidHash
      false
    end
  end

  # A locked user is refused whatever credential they still hold (session, m2m token, JWT):
  # User#active_for_authentication? is the check every login channel uses (thecore_auth_commons
  # >= 3.7.0; private ticket 6051).
  def active_or_reject(user)
    user.active_for_authentication? ? user : reject_unauthorized_connection
  end
end
