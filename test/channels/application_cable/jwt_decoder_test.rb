# frozen_string_literal: true

require 'test_helper'

module ApplicationCable
  # The JWT step of the WebSocket connection: the default decoder (BC-012, BC-013) and a registered
  # one (BC-014, the extension point model_driven_api uses).
  class JwtDecoderTest < ActionCable::Connection::TestCase
    tests ApplicationCable::Connection
    include CableConnectionTestHelpers

    test "BC-012 the default decoder accepts an HS256 token with exp signed with the app's secret" do
      connect params: { token: jwt_for(@user.id) }
      assert_equal @user, connection.current_user

      connect params: { token: jwt_for(@user.id.to_s) }
      assert_equal @user, connection.current_user
    end

    test 'BC-012 the default decoder rejects a token without exp' do
      no_exp = ::JWT.encode({ user_id: @user.id }, @secret, 'HS256')
      assert_reject_connection { connect params: { token: no_exp } }
    end

    test 'BC-012 the default decoder rejects expired, not yet valid, forged, unsigned and HS512 tokens' do
      assert_reject_connection { connect params: { token: jwt_for(@user.id, exp: 1.minute.ago.to_i) } }
      assert_reject_connection { connect params: { token: jwt_for(@user.id, nbf: 1.hour.from_now.to_i) } }
      assert_reject_connection { connect params: { token: jwt_for(@user.id, secret: 'not-the-server-secret') } }
      assert_reject_connection do
        connect params: { token: ::JWT.encode({ user_id: @user.id, exp: 1.hour.from_now.to_i }, nil, 'none') }
      end
      assert_reject_connection { connect params: { token: jwt_for(@user.id, algorithm: 'HS512') } }
    end

    test 'BC-012 the default decoder rejects a token without user_id or of no user' do
      assert_reject_connection do
        connect params: { token: ::JWT.encode({ sub: @user.id, exp: 1.hour.from_now.to_i }, @secret, 'HS256') }
      end
      assert_reject_connection { connect params: { token: jwt_for(-1) } }
    end

    test "BC-013 the default decoder's secret is Rails.application.secret_key_base, not ENV or credentials" do
      app_secret = "app-secret-#{SecureRandom.hex(32)}"
      with_app_secret(app_secret) do
        connect params: { token: jwt_for(@user.id, secret: app_secret) }
        assert_equal @user, connection.current_user

        assert_reject_connection { connect params: { token: jwt_for(@user.id, secret: ENV.fetch('SECRET_KEY_BASE')) } }
      end
    end

    test "BC-014 a registered decoder's Hash payload decides, with string or symbol keys" do
      with_jwt_decoder(->(token) { token == 'x' ? { 'user_id' => @user.id } : raise('refused') }) do
        connect params: { token: 'x' }
        assert_equal @user, connection.current_user
      end

      with_jwt_decoder(->(_token) { { user_id: @user.id } }) do
        connect params: { token: 'x' }
        assert_equal @user, connection.current_user
      end
    end

    test 'BC-014 a registered decoder that raises refuses even a token the default accepts' do
      with_jwt_decoder(->(_token) { raise 'Token is invalidated by new login' }) do
        assert_reject_connection { connect params: { token: jwt_for(@user.id) } }
        assert_nil ThecoreBackendCommons.decode_jwt(jwt_for(@user.id))
      end
    end

    test 'BC-014 a registered decoder returning nil or an Array refuses' do
      with_jwt_decoder(->(_token) {}) do
        assert_reject_connection { connect params: { token: 'x' } }
      end

      with_jwt_decoder(->(_token) { [{ 'user_id' => @user.id }] }) do
        assert_reject_connection { connect params: { token: 'x' } }
      end
    end

    private

    # The app's secret as a host sets it (credentials, SECRET_KEY_BASE, development's local secret):
    # config.secret_key_base, which Rails.application.secret_key_base returns.
    def with_app_secret(secret)
      previous = Rails.application.config.secret_key_base
      Rails.application.config.secret_key_base = secret
      yield
    ensure
      Rails.application.config.secret_key_base = previous
    end
  end
end
