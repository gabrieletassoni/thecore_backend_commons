# In-app delivery of Web Push messages: a user listens to their own subscribers' streams.
# Frontend contract: docs/frontend/action-cable.md.
class PushNotificationChannel < ApplicationCable::Channel
  def self.stream_name(subscriber)
    "push_notifications_subscriber_#{subscriber.id}"
  end

  # Delivers +payload+ (the Web Push payload: id, title, body, sent_at, type, url, icon) on the
  # subscriber's stream. Called by PushNotificationService after every Web Push attempt (BC-040).
  def self.broadcast_message(subscriber, payload)
    ActionCable.server.broadcast(stream_name(subscriber), payload)
  end

  def subscribed
    if params[:subscriber_id].present?
      subscriber = PushSubscriber.active.find_by(id: params[:subscriber_id], user_id: current_user.id)
      stream_from self.class.stream_name(subscriber) if subscriber
    # user_id is compared as a string: "<id>abc" is not the user (BC-039, #30).
    elsif params[:user_id].present? && params[:user_id].to_s == current_user.id.to_s
      PushSubscriber.active.where(user_id: current_user.id).each do |sub|
        stream_from self.class.stream_name(sub)
      end
    end
  end

  def unsubscribed; end
end
