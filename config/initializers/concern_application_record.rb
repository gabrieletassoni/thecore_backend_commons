require "active_support/concern"

module BaseApplicationRecordConcern
  extend ActiveSupport::Concern
  included do
    # Add to all the models the ability to manage rich text content
    has_rich_text :rich_content

    # Add to all the models the ability to manage attached assets with remove and append functionality
    has_many_attached :assets

    attr_accessor :remove_assets, :append_assets

    after_commit :manage_assets

    # Broadcast messages via ActionCable for create, update, destroy actions. The "valid: false"
    # message waits for the transaction around the save to end (see validation_ko).
    after_validation :validation_ko

    after_commit :message_ok

    after_rollback :message_ko

    # Record-change messages for this class and its subclasses (BC-024, #22): any model or ATOM can
    # set it to false. Users and roles are never announced: off for User and Role, so a subclass of
    # User (an Admin STI child) inherits it off.
    class_attribute :broadcast_record_changes, instance_accessor: false, default: %w[User Role].exclude?(name)

    cattr_accessor :json_attrs
    self.json_attrs = ::ThecoreBackendCommons.smart_merge (json_attrs || {}), {
      methods: [:assets_paths, :rich_content_html],
    }
  end

  # Only a failed save announces "valid: false" (BC-021, #23): create and update go through these
  # two, while a bare valid? or invalid? (a form check, a dry run) announces nothing.
  def save(...)
    announcing_invalid_save { super }
  end

  def save!(...)
    announcing_invalid_save { super }
  end

  private

  def announcing_invalid_save
    previous = @announcing_invalid_save
    @announcing_invalid_save = true
    yield
  ensure
    @announcing_invalid_save = previous
  end

  def rich_content_html
    rich_content&.body&.to_html
  end

  def assets_paths
    # Returns the array of URLs for the assets attached to the project
    assets.map do |asset|
      {
        id: asset.id,
        filename: asset.filename.to_s,
        content_type: asset.content_type,
        url: Rails.application.routes.url_helpers.rails_blob_url(asset, only_path: true),
      }
    end
  end

  # Record-change notifications (ThecoreBackendCommons::ActivityLog): off unless the installation
  # turns them on, and never carrying the record itself.
  # Validation runs before any transaction callback knows the action: a new record is a create,
  # anything else an update (a destroy is never validated).
  # The message leaves after the rollback (#11): with Solid Cable a broadcast is a row in the app's
  # database, and one written inside the save's transaction would be rolled back with the invalid
  # save. It is registered on the transaction that is open now: the save's own one (always rolled
  # back for an invalid record), or the caller's outer transaction, whichever way that one ends.
  # A bare valid? announces nothing (see save). The outcome is captured now, since the rollback
  # restores the record's state.
  def validation_ko
    return unless @announcing_invalid_save && errors.any?

    outcome = { action: new_record? ? :create : :update, success: false, valid: false, errors: errors.full_messages.uniq }
    announce = -> { broadcast_record_change(**outcome) }
    transaction = self.class.current_transaction
    transaction.after_rollback(&announce)
    transaction.after_commit(&announce)
  end

  def message_ok
    broadcast_record_change(action: detect_action, success: true, valid: true, errors: [])
  end

  def message_ko
    broadcast_record_change(action: detect_action, success: false, valid: true, errors: [])
  end

  def broadcast_record_change(**outcome)
    return unless self.class.broadcast_record_changes

    ThecoreBackendCommons::ActivityLog.broadcast(self, **outcome)
  end

  def detect_action
    return :create if transaction_include_any_action?([:create])
    return :update if transaction_include_any_action?([:update])
    :destroy
  end

  def manage_assets
    # 1. Gestione CANCELLAZIONE
    if remove_assets.present?
      ids_to_remove = remove_assets
      self.remove_assets = nil # Evita loop o doppie esecuzioni

      Array(ids_to_remove).each do |id|
        # Nota: usiamo purge per eliminare definitivamente file e blob
        assets.find_by(id: id)&.purge
      end
    end

    # 2. Gestione AGGIUNTA (APPEND)
    if append_assets.present?
      files_to_attach = append_assets

      # Fondamentale: svuotare prima di attach per evitare ricorsione
      # se attach dovesse innescare un nuovo save callbacks
      self.append_assets = nil

      assets.attach(files_to_attach)
    end
  end
end
