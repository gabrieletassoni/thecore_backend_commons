# frozen_string_literal: true

require 'test_helper'

module ApplicationCable
  # The JWT step of the WebSocket connection: the default decoder (BC-012, BC-013) and a registered
  # one (BC-014, the extension point model_driven_api uses).
  class JwtDecoderTest < ActionCable::Connection::TestCase
    tests ApplicationCable::Connection
    include CableConnectionTestHelpers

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
  end
end
