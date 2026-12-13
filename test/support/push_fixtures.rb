# frozen_string_literal: true

# A user with one subscriber and one message, for the Web Push service tests.
module PushFixtures
  extend ActiveSupport::Concern

  included do
    setup do
      @user = create_user(email: 'service_test@example.com')
      @subscriber = PushSubscriber.subscribe_for(@user, endpoint: 'https://example.com/push/service1',
                                                        p256dh: 'p256dh_key', auth: 'auth_token')
      @message = PushMessage.create!(push_subscriber: @subscriber, title: 'Test Title', body: 'Test Body',
                                     url: 'https://example.com', icon: '/icon.png')
    end
  end

  private

  # A minimal response double for WebPush's error constructors.
  def double_response(status_code)
    response = Object.new
    response.define_singleton_method(:code) { status_code.to_s }
    response.define_singleton_method(:message) { "Error #{status_code}" }
    response.define_singleton_method(:body) { '' }
    response
  end
end
