# frozen_string_literal: true

require 'test_helper'
require 'open3'

# BC-090: the concerns this gem includes into reloadable classes are still there after a development
# code reload (#46). Test and production never reload, so a child process boots the Dummy app in
# development.
class ConnectionReloadTest < ActiveSupport::TestCase
  CLEAN_ENV = { 'RAILS_ENV' => 'development', 'JUNIT_REPORT_DIR' => nil, 'RUBYOPT' => nil }.freeze

  CONCERNS = {
    'ApplicationCable::Connection' => 'CableConnectionConcern'
  }.freeze

  PROBE = <<~RUBY.freeze
    concerns = #{CONCERNS.inspect}
    snapshot = lambda do
      concerns.to_h { |klass, concern| [klass, klass.constantize.include?(concern.constantize)] }.merge(
        'identifiers' => ApplicationCable::Connection.identifiers.to_a
      )
    end
    classes = concerns.keys.to_h { |name| [name, name.constantize] }
    before = snapshot.call
    Rails.application.reloader.reload!
    reloaded = classes.reject { |name, klass| name.constantize.equal?(klass) }.keys
    print JSON.generate(before: before, after: snapshot.call, reloaded: reloaded)
  RUBY

  test 'BC-090 the WebSocket connection keeps its authentication after a code reload' do
    dummy = File.expand_path('../dummy', __dir__)
    output, status = Open3.capture2e(CLEAN_ENV, 'bin/rails', 'runner', PROBE, chdir: dummy)
    assert status.success?, output
    result = JSON.parse(output.lines.last.to_s)

    assert_equal CONCERNS.keys, result['reloaded'], 'the reload must rebuild every class'
    CONCERNS.each_key { |klass| assert result['before'][klass], "#{klass} has its concern at boot" }
    assert_equal result['before'], result['after']
    assert_equal ['current_user'], result['after']['identifiers']
  end
end
