# frozen_string_literal: true

require 'test_helper'

module ApplicationCable
  # Machine-to-machine tokens on the WebSocket (BC-008..BC-011, #19, #43), with REST's rules
  # (thecore-example-overrides' AuthorizeMachine2Machine): the SHA-256 digest in access_token_digest
  # (one indexed lookup), else the legacy bcrypt hash in encrypted_access_token, which moves to the
  # digest once accepted. Both columns are a host contract (kind C): each case adds what it needs.
  class M2mTokenTest < ActionCable::Connection::TestCase
    include CableConnectionTestHelpers

    tests ApplicationCable::Connection

    test 'BC-008 a token stored as access_token_digest connects as its user, and is rejected once locked' do
      with_m2m_columns(:access_token_digest) do
        @user.update!(access_token_digest: Digest::SHA256.hexdigest('m2m-secret'))

        connect params: { token: 'm2m-secret' }
        assert_equal @user, connection.current_user

        @user.update!(locked: true)
        assert_reject_connection { connect params: { token: 'm2m-secret' } }
      end
    end

    test 'BC-008 a legacy encrypted_access_token connects as its user, and is rejected once locked' do
      with_m2m_columns(:encrypted_access_token) do
        @user.update!(encrypted_access_token: BCrypt::Password.create('m2m-secret'))

        connect params: { token: 'm2m-secret' }
        assert_equal @user, connection.current_user

        @user.update!(locked: true)
        assert_reject_connection { connect params: { token: 'm2m-secret' } }
      end
    end

    test 'BC-008 with both columns a digest connects, and an accepted legacy token moves to the digest' do
      with_m2m_columns(:access_token_digest, :encrypted_access_token) do
        digested = create_user
        User.find(digested.id).update!(access_token_digest: Digest::SHA256.hexdigest('new-secret'))
        @user.update!(encrypted_access_token: BCrypt::Password.create('old-secret'))

        connect params: { token: 'new-secret' }
        assert_equal digested.id, connection.current_user.id

        connect params: { token: 'old-secret' }
        assert_equal @user, connection.current_user
        assert_equal [Digest::SHA256.hexdigest('old-secret'), nil],
                     User.where(id: @user.id).pick(:access_token_digest, :encrypted_access_token)

        connect params: { token: 'old-secret' }
        assert_equal @user, connection.current_user
      end
    end

    test "BC-008 a locked user's legacy token is refused and stays legacy" do
      with_m2m_columns(:access_token_digest, :encrypted_access_token) do
        @user.update!(encrypted_access_token: BCrypt::Password.create('old-secret'), locked: true)

        assert_reject_connection { connect params: { token: 'old-secret' } }
        assert_nil User.where(id: @user.id).pick(:access_token_digest)
      end
    end

    test 'BC-009 a corrupt legacy digest skips only that user' do
      with_m2m_columns(:encrypted_access_token) do
        @user.update!(encrypted_access_token: 'not-a-bcrypt')
        second = User.find(create_user.id)
        second.update!(encrypted_access_token: BCrypt::Password.create('m2m-secret'))

        connect params: { token: 'm2m-secret' }
        assert_equal second, connection.current_user
      end
    end

    test 'BC-010 without either column only the JWT step runs and the transaction survives' do
      assert_not User.column_names.intersect?(%w[encrypted_access_token access_token_digest])

      assert_reject_connection { connect params: { token: 'm2m-secret' } }
      assert User.exists?(@user.id), 'the transaction is not aborted'

      connect params: { token: jwt_for(@user.id) }
      assert_equal @user, connection.current_user
    end

    test 'BC-011 a token containing a dot is never an m2m token and goes to the JWT decoder' do
      with_m2m_columns(:access_token_digest, :encrypted_access_token) do
        @user.update!(encrypted_access_token: BCrypt::Password.create('aaa.bbb.ccc'))
        create_user.then { |u| User.find(u.id).update!(access_token_digest: Digest::SHA256.hexdigest('aaa.bbb')) }

        assert_reject_connection { connect params: { token: 'aaa.bbb.ccc' } }
        assert_reject_connection { connect params: { token: 'aaa.bbb' } }

        connect params: { token: jwt_for(@user.id) }
        assert_equal @user, connection.current_user
      end
    end

    private

    # thecore-example-overrides' columns, added inside the test's transaction (rolled back with it).
    def with_m2m_columns(*columns)
      connection = ActiveRecord::Base.connection
      columns.each { |column| connection.add_column :users, column, :string }
      connection.add_index :users, :access_token_digest, unique: true if columns.include?(:access_token_digest)
      User.reset_column_information
      @user = User.find(@user.id)
      yield
    ensure
      User.reset_column_information
    end
  end
end
