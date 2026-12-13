# frozen_string_literal: true

# Users of the Dummy app are thecore_auth_commons' real User (#35): Devise's validations apply, so a
# user needs a password that passes them.
module TestUsers
  PASSWORD = 'Passw0rd!'

  def create_user(email: "user-#{SecureRandom.hex(4)}@example.com", **attributes)
    User.create!(email: email, password: PASSWORD, password_confirmation: PASSWORD, **attributes)
  end
end

ActiveSupport.on_load(:active_support_test_case) { include TestUsers }
