ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require_relative "test_helpers/session_test_helper"
require_relative "test_helpers/ledger_test_helper"
require_relative "test_helpers/visa_test_helper"
require_relative "test_helpers/mukando_test_helper"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    include LedgerTestHelper
    include MukandoTestHelper
    include ActiveJob::TestHelper
  end
end

class ActionDispatch::IntegrationTest
  include LedgerTestHelper
  include VisaTestHelper
end
