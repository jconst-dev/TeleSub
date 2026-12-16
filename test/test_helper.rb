ENV["RAILS_ENV"] ||= "test"

if ENV["COVERAGE"]
  require "simplecov"
  require "simplecov_json_formatter"
  SimpleCov.formatters = [ SimpleCov::Formatter::HTMLFormatter, SimpleCov::Formatter::JSONFormatter ]
  SimpleCov.start "rails" do
    enable_coverage :branch
    add_filter %w[/test/ /config/ /db/ /lib/tasks/]
    add_group "Models", "app/models"
    add_group "Controllers", "app/controllers"
    add_group "Services", "app/services"
    add_group "Jobs", "app/jobs"
    add_group "Queries", "app/queries"
    add_group "Policies", "app/policies"
    add_group "Documents", "app/documents"
    add_group "Serializers", "app/serializers"
  end
end

require_relative "../config/environment"
require "rails/test_help"
Dir[File.expand_path("support/**/*.rb", __dir__)].each { |f| require f }

module ActiveSupport
  class TestCase
    parallelize(workers: ENV.fetch("PARALLEL_WORKERS", 1).to_i)
    include ActiveSupport::Testing::TimeHelpers
    include TestData
    include Stubbing
    include ActionMailer::TestHelper

    setup { Rails.cache.clear }
  end
end

class ActionDispatch::IntegrationTest
  include ApiSession
end
