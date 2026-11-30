Rails.application.configure do
  config.after_initialize do
    Integer.send(:include, FixnumConcern)
    String.send(:include, StringConcern)
    ApplicationCable::Connection.send(:include, CableConnectionConcern)
    # BaseApplicationRecordConcern and ThecoreBackendCommonsUserConcern are applied to each model as
    # it is defined: see ThecoreBackendCommons::Engine ("thecore_backend_commons.default_modules").
  end
end
