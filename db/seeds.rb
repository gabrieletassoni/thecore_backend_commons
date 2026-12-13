puts "Loading ThecoreBackendCommons seeds"
Thecore::Seed.save_setting :main, :app_name, "The Core by Gabriele Tassoni"

puts "Loading ThecoreBackendCommons SMTP config"
# No smtp.delivery_method: nothing reads it (BC-054); an existing row is left alone.
Thecore::Seed.save_setting :smtp, :from, ""
Thecore::Seed.save_setting :smtp, :address, ""
Thecore::Seed.save_setting :smtp, :port, ""
Thecore::Seed.save_setting :smtp, :domain, ""
Thecore::Seed.save_setting :smtp, :user_name, ""
Thecore::Seed.save_setting :smtp, :password, ""
Thecore::Seed.save_setting :smtp, :authentication, ""
Thecore::Seed.save_setting :smtp, :enable_starttls_auto, ""

puts "Loading ThecoreBackendCommons VAPID config"
require "web-push"
# A blank public key means no usable pair: both keys of a new pair are written directly, since
# save_setting would keep a leftover private key that does not match the new public one (BC-041).
unless ThecoreSettings::Setting.where(ns: :vapid, key: :public_key).where.not(raw: [nil, ""]).exists?
  vapid_key = WebPush.generate_key
  { public_key: vapid_key.public_key, private_key: vapid_key.private_key }.each do |key, value|
    ThecoreSettings::Setting.find_or_initialize_by(ns: "vapid", key: key.to_s).update!(raw: value)
  end
  Settings.unload!
  puts "  Generated new VAPID key pair: every browser must subscribe again (existing push subscriptions stop working)"
end
Thecore::Seed.save_setting :vapid, :contact_email, "" unless ThecoreSettings::Setting.where(ns: :vapid, key: :contact_email).exists?
Thecore::Seed.save_setting :vapid, :max_messages_per_subscriber, "500" unless ThecoreSettings::Setting.where(ns: :vapid, key: :max_messages_per_subscriber).exists?
puts "Loading ThecoreBackendCommons Action Cable config"
# Record-change notifications on the "messages" room (ActivityLogChannel): off unless an admin sets
# it to "true". save_setting writes only when the value is blank, so an admin's choice survives
# every deploy. See docs/frontend/action-cable.md.
Thecore::Seed.save_setting :action_cable, :broadcast_record_changes, "false"
