require "test_helper"
require "capybara/cuprite"

# Cuprite talks to Chrome over CDP, so no chromedriver is needed. Set
# BROWSER_PATH to point at a specific Chrome/Chromium binary.
Capybara.register_driver(:kitchen_table_cuprite) do |app|
  Capybara::Cuprite::Driver.new(app,
    window_size: [ 400, 860 ], # phone-first, like the PRD
    browser_path: ENV["BROWSER_PATH"].presence,
    browser_options: { "no-sandbox" => nil },
    process_timeout: 20, timeout: 15, js_errors: true, headless: true)
end

# Ledger updates arrive as Turbo Streams after a round trip; on a busy CI box
# that can take longer than Capybara's 2s default (seen flaking on main).
Capybara.default_max_wait_time = 6

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :kitchen_table_cuprite

  # Real browser + real server threads: commits must be visible across
  # connections, so no wrapping transaction here.
  self.use_transactional_tests = false

  # Start and finish every test with empty tables, so rows committed by an
  # earlier test (or by `db:seed:replant` in bin/ci) can't break fixture FKs.
  def before_setup
    truncate_all_tables
    # Sign-in is rate limited (10 per 3 minutes, counted in Rails.cache, a
    # memory store shared with the in-process server). The whole system suite
    # signs in more often than that; each test starts with a fresh count.
    Rails.cache.clear
    super
  end

  teardown { truncate_all_tables }

  def truncate_all_tables
    connection = ActiveRecord::Base.connection
    tables = connection.tables - %w[schema_migrations ar_internal_metadata]
    connection.execute("TRUNCATE #{tables.map { connection.quote_table_name(it) }.join(", ")} RESTART IDENTITY CASCADE")
  end

  # Run jobs (stamps, celebrations) inline like the app's live queue would.
  # A job set for later (a push two minutes after a spend) never runs here:
  # the inline adapter refuses those, and a browser test has no "later".
  class InlineNow < ActiveJob::QueueAdapters::InlineAdapter
    def enqueue_at(*) = nil
  end

  def queue_adapter_for_test = InlineNow.new

  def assert_envelope(name, inside)
    assert_selector ".slot", text: /#{Regexp.escape(name)}\s+#{Regexp.escape(inside)}(\s|\z)/
  end

  # Chips hide their radio inputs; click the visible label.
  def pick_chip(label)
    find("label.chip", text: label).click
  end

  # Tests that aren't about the welcome tour start as returning members.
  def sign_in_through_ui(user, password: "password123", welcome: false)
    user.update!(tour_seen_at: Time.current) unless welcome
    visit new_session_path
    fill_in "Email", with: user.email_address
    fill_in "Password", with: password
    click_on "Sign in"
    assert_no_current_path new_session_path
  end

  # Every feature lives under a tab (phone width): Plan holds bills,
  # income, shopping, debt and the coach; Money holds activity, the month,
  # loans, the savings pot, funding and mukando. NavigationHelper.
  def navigate_to(section, item = nil)
    find("#tab-#{section}").click
    find("#hub-#{item}").click if item
  end

  # The person's menu (a popover) behind the avatar in the top bar.
  def open_menu_item(selector)
    find("#app-menu-button").click
    find(selector).click
  end

  # data-turbo-confirm opens Dura's own dialog (lib/confirm.js), not the
  # browser's confirm(): answer it like a person would.
  def accept_confirm_dialog(text = nil)
    yield
    within("dialog.confirm-dialog[open]") do
      assert_text text if text
      find("button[value=ok]").click
    end
    assert_no_selector "dialog.confirm-dialog[open]"
  end

  def dismiss_confirm_dialog(text = nil)
    yield
    within("dialog.confirm-dialog[open]") do
      assert_text text if text
      find("button[value=cancel]").click
    end
    assert_no_selector "dialog.confirm-dialog[open]"
  end

  def open_envelope(name)
    find(".slot", text: name).click
    assert_selector "#sheet .env-acts"
  end
end
