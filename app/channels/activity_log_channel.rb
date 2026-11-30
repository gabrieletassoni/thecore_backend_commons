# Record-change notifications (ThecoreBackendCommons::ActivityLog). The room exists only when the
# installation turns broadcasting on: otherwise the subscription is rejected. Frontend contract:
# docs/frontend/action-cable.md.
class ActivityLogChannel < ApplicationCable::Channel
  def subscribed
    return reject unless ThecoreBackendCommons::ActivityLog.enabled?

    stream_from ThecoreBackendCommons::ActivityLog::ROOM
  end

  def unsubscribed
    # Any cleanup needed when channel is unsubscribed
  end

  # Connection check for clients: the answer goes back to the sender only, never to the room.
  def receive(data)
    return unless data["namespace"] == "subscriptions"

    transmit({ message: "ActionCable is connected and received: #{data["message"]}", topic: data["topic"].presence || "general" })
  end
end
