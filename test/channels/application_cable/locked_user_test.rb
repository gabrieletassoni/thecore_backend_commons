# frozen_string_literal: true

require 'test_helper'

module ApplicationCable
  # BC-015: a locked user is refused at connect, and the WebSockets they have open are closed when
  # they are locked (#20).
  class LockedUserTest < ActionCable::Connection::TestCase
    include CableConnectionTestHelpers
    include ActionCable::TestHelper

    tests ApplicationCable::Connection

    test 'BC-015 a user found by JWT or m2m token who is locked is refused at connect' do
      @user.update!(locked: true)
      assert_reject_connection { connect params: { token: jwt_for(@user.id) } }
    end

    test 'BC-015 locking a user disconnects the WebSockets they have open' do
      assert_broadcast_on("action_cable/#{@user.to_gid_param}", { type: 'disconnect', reconnect: true }) do
        @user.update!(locked: true)
      end
    end

    test 'BC-015 saving a user without locking them disconnects nothing' do
      assert_no_broadcasts("action_cable/#{@user.to_gid_param}") do
        @user.update!(email: "renamed-#{SecureRandom.hex(4)}@example.com")
      end

      @user.update!(locked: true)
      assert_no_broadcasts("action_cable/#{@user.to_gid_param}") do
        @user.update!(email: "again-#{SecureRandom.hex(4)}@example.com")
      end
    end
  end
end
