require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

require_relative "../lib/middleware/canonical_host"

module Dura
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks middleware])

    # One public address: other host names redirect to CANONICAL_HOST (when set).
    config.middleware.insert_before 0, Middleware::CanonicalHost

    # structure.sql keeps the deferred zero-sum constraint trigger on postings.
    config.active_record.schema_format = :sql

    # Receipts are only ever served through ReceiptsController (tenancy-checked,
    # short-lived URLs). The default Active Storage routes include permanent
    # signed blob URLs, so we draw only the routes we need (see config/routes.rb).
    config.active_storage.draw_routes = false

    # Coach guardrails (PRD §8.6)
    config.x.coach.daily_message_limit = ENV.fetch("COACH_DAILY_LIMIT", 30).to_i
    config.x.coach.history_size = 10
    # Receipt reading (PRD §8.5) is v1.1 and off unless explicitly enabled.
    config.x.receipt_reading = ENV["RECEIPT_READING"] == "1"

    config.generators do |g|
      g.test_framework :test_unit, fixture: true
    end
  end
end
