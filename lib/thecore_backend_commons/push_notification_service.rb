module ThecoreBackendCommons
  class PushNotificationService
    MAX_MESSAGES_DEFAULT = 500

    def self.dispatch(subscriber, message)
      new(subscriber, message).dispatch
    end

    def initialize(subscriber, message)
      @subscriber = subscriber
      @message = message
    end

    # Sends the Web Push, unless the subscriber is expired (BC-037: nothing is attempted, the message
    # stays unsent). Any failure other than an expired subscription is logged and the message is
    # returned unsent (BC-035): PushDispatchJob turns that into a job failure.
    # After every attempt, sent or failed, the same payload goes to the subscriber's Action Cable
    # stream (PushNotificationChannel.broadcast_message, BC-040).
    def dispatch
      return @message if @subscriber.expired_at.present?

      begin
        send_push
        prune_old_messages
      rescue StandardError => e
        Rails.logger.error("[PushNotificationService] dispatch failed: #{e.message}")
      end
      deliver_on_stream
      @message
    end

    private

    def send_push
      WebPush.payload_send(
        message: JSON.generate(payload),
        endpoint: @subscriber.endpoint,
        p256dh: @subscriber.p256dh,
        auth: @subscriber.auth,
        vapid: vapid_options
      )
      @message.update!(sent_at: Time.current)
    rescue WebPush::ExpiredSubscription, WebPush::InvalidSubscription
      @subscriber.expire!
    end

    def deliver_on_stream
      PushNotificationChannel.broadcast_message(@subscriber, payload)
    rescue StandardError => e
      Rails.logger.error("[PushNotificationService] stream message not sent: #{e.class}: #{e.message}")
    end

    def payload
      {
        id: @message.id,
        title: @message.title,
        body: @message.body,
        sent_at: @message.created_at.iso8601,
        type: @message.message_type,
        url: @message.url,
        icon: @message.icon
      }.compact
    end

    def vapid_options
      {
        public_key: setting(:vapid, :public_key),
        private_key: setting(:vapid, :private_key),
        subject: "mailto:#{vapid_contact}"
      }
    end

    # The VAPID subject's contact: vapid.contact_email, else smtp.from, else admin@example.com (BC-033).
    def vapid_contact
      setting(:vapid, :contact_email).presence || setting(:smtp, :from).presence || 'admin@example.com'
    end

    # vapid.max_messages_per_subscriber when it is a whole number of at least 1, else 500 (BC-036).
    def message_limit
      limit = Integer(setting(:vapid, :max_messages_per_subscriber).to_s.strip, 10, exception: false)
      limit && limit >= 1 ? limit : MAX_MESSAGES_DEFAULT
    end

    def setting(namespace, key)
      ThecoreSettings::Setting.where(ns: namespace, key: key).pick(:raw)
    end

    def prune_old_messages
      limit = message_limit
      count = @subscriber.push_messages.count
      return unless count > limit

      oldest_ids = @subscriber.push_messages.order(created_at: :asc).limit(count - limit).pluck(:id)
      PushMessage.where(id: oldest_ids).delete_all
    end
  end
end
