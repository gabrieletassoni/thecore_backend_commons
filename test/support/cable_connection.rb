# frozen_string_literal: true

require 'jwt'
require 'bcrypt'

# Shared by the WebSocket connection tests (BC-001..BC-015).
module CableConnectionTestHelpers
  extend ActiveSupport::Concern

  included do
    setup do
      @user = create_user(email: "cable-#{SecureRandom.hex(4)}@example.com")
      @secret = Rails.application.credentials[:secret_key_base].presence || ENV.fetch('SECRET_KEY_BASE', nil)
    end
  end

  private

  def jwt_for(user_id, secret: @secret, algorithm: 'HS256', **claims)
    ::JWT.encode({ user_id: user_id, exp: 1.hour.from_now.to_i }.merge(claims), secret, algorithm)
  end

  def with_jwt_decoder(decoder)
    default = ThecoreBackendCommons.jwt_decoder
    ThecoreBackendCommons.jwt_decoder = decoder
    yield
  ensure
    ThecoreBackendCommons.jwt_decoder = default
  end

  def warden_returning(user)
    Struct.new(:user).new(user)
  end

  # The m2m column comes from thecore-example-overrides, above this gem, so the Dummy app leaves it
  # out; added inside the test's transaction, it is rolled back with it.
  def with_m2m_token_column
    ActiveRecord::Base.connection.add_column :users, :encrypted_access_token, :string
    User.reset_column_information
    @user = User.find(@user.id)
    yield
  ensure
    User.reset_column_information
  end
end
