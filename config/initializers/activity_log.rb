# Saving an action_cable setting forgets ActivityLog's cached value in this process at once
# (ThecoreBackendCommons::ActivityLog::SettingHook), saving a main one TimeZoneAware's server zone
# (TimeZoneAware::SettingHook). to_prepare re-runs on reload: include once.
Rails.application.config.to_prepare do
  [ThecoreBackendCommons::ActivityLog::SettingHook, TimeZoneAware::SettingHook].each do |hook|
    ThecoreSettings::Setting.include(hook) unless ThecoreSettings::Setting.include?(hook)
  end
end
