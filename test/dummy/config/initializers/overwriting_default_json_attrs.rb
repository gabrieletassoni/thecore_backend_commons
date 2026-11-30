# Stands for model_driven_api's ModelDrivenApiDefaultJsonAttrs: another gem's default module,
# registered in to_prepare, that sets json_attrs WITHOUT merging. BaseApplicationRecordConcern must
# still end up with its methods merged in, whatever order the gems register in (GitHub #7).
module DummyOverwritingDefaultJsonAttrs
  extend ActiveSupport::Concern

  included do
    cattr_accessor :json_attrs
    self.json_attrs = { except: [] }
  end
end

Rails.application.configure do
  config.to_prepare do
    ThecoreBackendCommons::DefaultModuleRegistry.register(DummyOverwritingDefaultJsonAttrs)
  end
end
