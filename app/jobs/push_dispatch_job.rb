# Sends one PushMessage (model_driven_api enqueues one per subscriber for bulk and broadcast pushes).
class PushDispatchJob < ApplicationJob
  # Raised when the Web Push failed for a reason other than an expired subscription, so
  # thecore_background_jobs' failure policy records it (jobs monitor, THECORE_JOB_RETRIES): BC-035.
  class NotDelivered < StandardError; end

  queue_as { ThecoreBackgroundJobs.queue_name(:default) }

  def perform(push_message_id)
    message = PushMessage.find_by(id: push_message_id)
    return unless message

    subscriber = message.push_subscriber
    ThecoreBackendCommons::PushNotificationService.dispatch(subscriber, message)
    return if message.sent_at.present? || subscriber.reload.expired_at.present?

    raise NotDelivered, "PushMessage##{message.id} not delivered to PushSubscriber##{subscriber.id} (see the log)"
  end
end
