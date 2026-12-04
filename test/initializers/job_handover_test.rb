require "test_helper"
require "open3"
require "rbconfig"

# The queue adapter, the no-retries failure policy and the generic failure logger belong to
# thecore_background_jobs since 3.1 (thecore ADR 0017, thecore_backend_commons#10): this gem only
# depends on it and must neither override them nor reference Sidekiq.
class JobHandoverTest < ActiveSupport::TestCase
  GEM_ROOT = File.expand_path("../..", __dir__)
  DUMMY_ROOT = File.expand_path("../dummy", __dir__)

  test "no shipped file references Sidekiq" do
    shipped = Dir.chdir(GEM_ROOT) { Dir["{app,config,db,lib}/**/*", "*.gemspec"].select { |f| File.file?(f) } }
    offenders = shipped.select { |f| File.read(File.join(GEM_ROOT, f)).match?(/sidekiq/i) }
    assert_empty offenders, "Sidekiq is still referenced in: #{offenders.join(", ")}"
  end

  test "the job failure policy and logger live in thecore_background_jobs, not here" do
    refute ThecoreBackendCommons.const_defined?(:JobFailurePolicy, false)
    refute ThecoreBackendCommons.const_defined?(:DiscardedJobLogger, false)
    assert defined?(ThecoreBackgroundJobs::JobFailurePolicy)
    assert_includes ThecoreBackgroundJobs.job_failure_handlers, ThecoreBackgroundJobs::DiscardedJobLogger
  end

  test "the gem depends on the thecore_background_jobs minor that owns them" do
    spec = Gem::Specification.load(File.join(GEM_ROOT, "thecore_backend_commons.gemspec"))
    dependency = spec.runtime_dependencies.find { |d| d.name == "thecore_background_jobs" }
    assert_equal Gem::Requirement.new("~> 3.1"), dependency.requirement
  end

  test "in production the app runs its jobs on the adapter thecore_background_jobs imposes" do
    script = 'require "./config/environment"; puts "adapter=#{Rails.application.config.active_job.queue_adapter}"'
    env = { "RAILS_ENV" => "production", "SECRET_KEY_BASE" => SecureRandom.hex(64) }
    output, status = Open3.capture2e(env, RbConfig.ruby, "-e", script, chdir: DUMMY_ROOT)
    assert status.success?, "production boot failed:\n#{output.lines.last(20).join}"
    assert_includes output, "adapter=solid_queue"
  end
end
