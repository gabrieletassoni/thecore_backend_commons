# to_prepare runs at boot and after every development code reload, which rebuilds the host's
# ApplicationCable::Connection without what is included into it (BC-090, #46).
Rails.application.config.to_prepare do
  ApplicationCable::Connection.include CableConnectionConcern
  # BaseApplicationRecordConcern and ThecoreBackendCommonsUserConcern are applied to each model as
  # it is defined: see ThecoreBackendCommons::Engine ("thecore_backend_commons.default_modules").
end
