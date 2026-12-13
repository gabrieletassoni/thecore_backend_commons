# frozen_string_literal: true

require 'test_helper'

# BC-077: a failed login never says which part was wrong.
class DeviseLocalesTest < ActiveSupport::TestCase
  test 'BC-077 invalid and not_found_in_database read the same, in English and Italian' do
    { en: 'Invalid credentials or password.', it: 'Credenziali di accesso errate.' }.each do |locale, text|
      assert_equal text, I18n.t('devise.failure.user.invalid', locale: locale)
      assert_equal text, I18n.t('devise.failure.user.not_found_in_database', locale: locale)
    end
  end
end
