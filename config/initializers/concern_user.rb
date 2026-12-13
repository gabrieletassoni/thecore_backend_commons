# Included into the host's User (thecore_auth_commons') by the engine initializer
# "thecore_backend_commons.default_modules" (DefaultModuleRegistry).
module ThecoreBackendCommonsUserConcern
  extend ActiveSupport::Concern

  included do
    has_many :push_subscribers, dependent: :destroy
    # The recipients keep the messages a destroyed user sent (BC-030, #28).
    has_many :sent_push_messages, class_name: "PushMessage", foreign_key: :sender_user_id, dependent: :nullify

    # Action Cable authenticates only on connect: a user locked while a WebSocket is open would keep
    # receiving until it dropped. Locking closes their connections (BC-015, #20).
    after_commit :disconnect_web_sockets, if: -> { has_attribute?(:locked) && saved_change_to_locked?(to: true) }
  end

  private

  # Every server process holding one of this user's connections closes it (the internal channel
  # "action_cable/<gid>" goes through the cable adapter). A failure never fails the lock.
  def disconnect_web_sockets
    ActionCable.server.remote_connections.where(current_user: self).disconnect
  rescue StandardError => e
    Rails.logger.error("[ThecoreBackendCommons] WebSockets of User##{id} not disconnected: #{e.class}: #{e.message}")
    Rails.error.report(e, handled: true, context: { model: self.class.name, id: id })
  end
end
