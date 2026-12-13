# frozen_string_literal: true

require 'test_helper'
require 'rake'

module ThecoreBackendCommons
  # BC-052, BC-053: the SMTP tester and its rake task (#16).
  class SmtpTesterTest < ActiveSupport::TestCase
    # Captures the mails Mail::SMTP would send, or raises, while a test asks for it.
    module FakeSmtp
      def deliver!(mail)
        fake = Thread.current[:fake_smtp]
        return super unless fake
        raise fake if fake.is_a?(Exception)

        fake << mail
      end
    end
    Mail::SMTP.prepend(FakeSmtp)

    setup do
      ThecoreSettings::Setting.where(ns: %w[smtp main mytask]).delete_all
      set(:smtp, :address, 'smtp.example.com')
    end

    def set(namespace, key, raw)
      ThecoreSettings::Setting.find_or_initialize_by(ns: namespace.to_s, key: key.to_s).update!(raw: raw)
    end

    def run_tester(recipient, smtp: [])
      Thread.current[:fake_smtp] = smtp
      result = nil
      output = capture_io { result = SmtpTester.call(recipient) }.first
      [result, output]
    ensure
      Thread.current[:fake_smtp] = nil
    end

    test 'BC-052 a recipient is required: no fallback, ERROR printed, false returned' do
      set(:mytask, :default_email, 'fallback@example.com')
      sent = []

      result, output = run_tester(nil, smtp: sent)

      assert_equal false, result
      assert_includes output, 'ERROR: No recipient given.'
      assert_empty sent
    end

    test 'BC-052 a blank smtp.address prints ERROR and returns false' do
      set(:smtp, :address, '')

      result, output = run_tester('you@example.com')

      assert_equal false, result
      assert_includes output, 'ERROR: smtp.address is not configured in ThecoreSettings.'
    end

    test 'BC-052 the test mail uses main.app_name, never the password, and returns true' do
      set(:main, :app_name, 'Acme Backend')
      set(:smtp, :from, 'noreply@acme.example')
      set(:smtp, :password, 's3cret-pw')
      sent = []

      result, output = run_tester('you@example.com', smtp: sent)

      assert_equal true, result
      assert_includes output, 'OK: email delivered successfully.'
      assert_not_includes output, 's3cret-pw'
      mail = sent.sole
      assert_equal [['you@example.com'], ['noreply@acme.example']], [mail.to, mail.from]
      assert_match(/\A\[Acme Backend\] SMTP test — \d{4}-\d\d-\d\d \d\d:\d\d:\d\d/, mail.subject)
      assert_includes mail.body.to_s, 'Acme Backend'
      assert_not_includes "#{mail.subject}#{mail.body}", 'MyTask'
    end

    test 'BC-052 the sender is smtp.from, else smtp.user_name, else noreply@localhost' do
      set(:smtp, :user_name, 'mailer@acme.example')
      sent = []
      run_tester('you@example.com', smtp: sent)
      set(:smtp, :user_name, '')
      run_tester('you@example.com', smtp: sent)

      assert_equal [['mailer@acme.example'], ['noreply@localhost']], sent.map(&:from)
    end

    test 'BC-052 a delivery error prints ERROR with its class and returns false' do
      result, output = run_tester('you@example.com', smtp: Errno::ECONNREFUSED.new('connect(2)'))

      assert_equal false, result
      assert_includes output, 'ERROR: Errno::ECONNREFUSED: Connection refused - connect(2)'
    end

    test 'BC-053 the rake task exits 1 with the ERROR line and no stack trace when the tester fails' do
      Rails.application.load_tasks unless Rake::Task.task_defined?('thecore_backend_commons:smtp:test')
      task = Rake::Task['thecore_backend_commons:smtp:test']
      task.reenable

      output = capture_io do
        error = assert_raises(SystemExit) { task.invoke }
        assert_equal 1, error.status
      end.first

      assert_includes output, 'ERROR: No recipient given.'
    end
  end
end
