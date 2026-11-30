# Saving an action_cable setting forgets ActivityLog's cached value in this process at once
# (ThecoreBackendCommons::ActivityLog::SettingHook). to_prepare re-runs on reload: include once.
Rails.application.config.to_prepare do
  hook = ThecoreBackendCommons::ActivityLog::SettingHook
  ThecoreSettings::Setting.include(hook) unless ThecoreSettings::Setting.include?(hook)
end
