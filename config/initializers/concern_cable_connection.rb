require 'active_support/concern'

module CableConnectionConcern
  extend ActiveSupport::Concern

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

    # Machine-to-machine token (thecore-example-overrides' User#generate_token!), with REST's rules
    # (its AuthorizeMachine2Machine): BC-008..BC-011, #19, #43. A token containing a dot (a JWT) is
    # never one.
    unless m.include?(".")
      m2m_user, legacy = find_m2m_user(m)
      if m2m_user
        active_or_reject(m2m_user)
        move_to_digest(m2m_user, m) if legacy
        return m2m_user
      end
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

  # The user of an m2m token. Both columns are optional (host contract, kind C: a host without
  # thecore-example-overrides has neither): the SHA-256 digest in access_token_digest, one indexed
  # lookup; else the legacy bcrypt hash in encrypted_access_token, one comparison per user still
  # holding one, where a hash that is not a valid bcrypt skips only its user (BC-009). Returns the
  # user and whether the token is a legacy one.
  def find_m2m_user(token)
    columns = User.column_names
    if columns.include?("access_token_digest")
      user = User.find_by(access_token_digest: Digest::SHA256.hexdigest(token))
      return [user, false] if user
    end
    return [nil, false] unless columns.include?("encrypted_access_token")

    [legacy_m2m_user(token), true]
  end

  def legacy_m2m_user(token)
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

  # An accepted legacy m2m token moves to the digest, as on REST (where the host has the column).
  def move_to_digest(user, token)
    return unless User.column_names.include?("access_token_digest")

    user.update_columns(access_token_digest: Digest::SHA256.hexdigest(token), encrypted_access_token: nil) # rubocop:disable Rails/SkipsModelValidations -- as thecore-example-overrides does
  end

  private

  # Behind a reverse proxy the backend's public origin is what Rails' request.base_url gives
  # (X-Forwarded-Proto and X-Forwarded-Host, read exactly as Rails reads them for URLs and checked
  # by config.hosts where the host sets it), not Action Cable's "<scheme>://<Host header>": a
  # handshake whose Origin is that base URL is accepted too (BC-087, #44), and so is one from a
  # sibling subdomain of that host on the same scheme (the other frontends of the installation:
  # ThecoreBackendCommons.sibling_origin?, BC-088, #45). A browser cannot set those headers on a
  # cross-site WebSocket, so this trusts nothing Rails does not already trust. Everything else goes
  # to Action Cable's own check (same origin, allowed_request_origins).
  def allow_request_origin?
    origin = env["HTTP_ORIGIN"]
    if origin.present? && server.config.allow_same_origin_as_host &&
       (origin == request.base_url ||
        ThecoreBackendCommons.sibling_origin?(origin, scheme: request.scheme, host: request.host))
      return true
    end

    super
  end
end
