require "test_helper"
require "stringio"
load Rails.root.join("cli/dura").to_s unless defined?(Dura::CLI)

# Notifications, phases 2 and 3, from the outside: the settings page, the
# places in the app that cause a security notice, the inbox of a person who
# only belongs to a savings group, the API and the CLI.
class NotificationsMoreWebTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 2, 10)
    @household = create_household(name: "Moyo family")
    @kuda = owner_of(@household)
    @tari = create_user("Tari")
    @household.memberships.create!(user: @tari, role: "member")
    @groceries = env(@household, "Groceries")
    perform_enqueued_jobs { cash_in!(@household, { @groceries => 100_000, @household.piggy => 50_000 }, user: @kuda) }
    Notification.delete_all
    clear_enqueued_jobs
    ActionMailer::Base.deliveries.clear
  end

  teardown { travel_back }

  def fan_out! = perform_enqueued_jobs(only: Notifications::FanOutJob)
  def kinds(user) = user.notifications.order(:id).pluck(:kind)
  def patch_setting(**params) = patch(notification_settings_path, params: params, as: :turbo_stream)

  def api(method, path, params: nil, token: @token)
    send(method, "/api/v1#{path}", params: params, headers: { "Authorization" => "Bearer #{token}" }, as: params && :json)
    response.parsed_body
  end

  # ---- settings ----

  test "settings: the new categories, every list, the waiting email and a savings group's level" do
    group, sisters = mukando_group!([ "Chipo" ])
    join_group!(group, sisters["Chipo"], @kuda)
    sign_in_as @kuda

    get settings_section_path("notifications")
    assert_response :success
    %w[needs_you money dates shopping coach].each { |key| assert_select "#notify-#{key}" }
    assert_select "#notify-security", text: /always sent/
    assert_select "#group-level-#{group.id} select option[selected][value=all]"

    patch_setting(category: "coach", push: "0")
    assert_response :success
    assert_not NotificationPreference.for(@kuda.reload, "coach").push

    patch_setting(category: "shopping", all_lists: "1")
    assert_equal true, NotificationPreference.for(@kuda.reload, "shopping").options["all_lists"]

    patch_setting(category: "needs_you", email: "0")
    preference = NotificationPreference.for(@kuda.reload, "needs_you")
    assert_not preference.email
    assert preference.push, "the email switch leaves push alone"

    patch_setting(group_id: group.id, group_level: "none")
    assert_response :success
    assert_equal "none", mem(group, @kuda).notifications_level
    patch_setting(group_id: group.id, group_level: "loud")
    assert_response :unprocessable_entity

    other, = mukando_group!([ "Rudo" ], name: "Not mine")
    patch_setting(group_id: other.id, group_level: "none")
    assert_response :not_found
  end

  test "the waiting email can be stopped from its own link, without signing in" do
    token = @kuda.generate_token_for(:notification_unsubscribe)
    get notification_unsubscribe_path(token: token)
    assert_response :success
    assert NotificationPreference.for(@kuda.reload, "needs_you").email, "opening the link changes nothing"

    post notification_unsubscribe_path, params: { token: token }
    assert_response :success
    assert_not NotificationPreference.for(@kuda.reload, "needs_you").email

    get notification_unsubscribe_path(token: "nope")
    assert_response :not_found
  end

  # ---- what causes a security notice ----

  test "signing in on a browser Dura has not seen this person use is told; the same browser again is not" do
    post session_path, params: { email_address: @kuda.email_address, password: "password123" }
    assert_response :redirect
    assert_no_enqueued_jobs(only: Notifications::FanOutJob) # the account is minutes old: its first sign-in anywhere

    delete session_path
    travel 1.hour
    post session_path, params: { email_address: @kuda.email_address, password: "password123" }
    assert_no_enqueued_jobs(only: Notifications::FanOutJob) # this browser already knows Kuda

    open_session do |phone|
      phone.post session_path, params: { email_address: @kuda.email_address, password: "password123" }
      phone.assert_response :redirect
    end
    assert_emails 1 do
      perform_enqueued_jobs(only: [ Notifications::FanOutJob, ActionMailer::MailDeliveryJob ])
    end
    assert_equal %w[new_sign_in], kinds(@kuda)
    assert_equal "New sign-in to your Dura account", ActionMailer::Base.deliveries.last.subject
  end

  test "a token made in settings or by the API, and a reset password, are each told" do
    sign_in_as @kuda
    post api_tokens_path, params: { api_token: { name: "Agent" } }
    assert_response :created
    post "/api/v1/tokens", params: { email_address: @kuda.email_address, password: "password123", name: "CLI" }, as: :json
    assert_response :created
    fan_out!
    assert_equal %w[api_token_created api_token_created], kinds(@kuda)

    patch password_path(@kuda.password_reset_token), params: { password: "another-pass-1", password_confirmation: "another-pass-1" }
    assert_redirected_to new_session_path
    fan_out!
    assert_equal "Your password was changed", @kuda.notifications.order(:id).last.text
  end

  test "removing a member tells the owners in the app and the person by email; handing over tells the new owner" do
    rudo = create_user("Rudo")
    @household.memberships.create!(user: rudo, role: "owner")
    clear_enqueued_jobs
    sign_in_as @kuda

    delete membership_path(@household.memberships.find_by!(user: @tari))
    assert_redirected_to memberships_path
    perform_enqueued_jobs(only: [ Notifications::FanOutJob, ActionMailer::MailDeliveryJob ])
    assert_equal "Tari was removed from Moyo family", rudo.notifications.sole.text
    assert_equal 0, @tari.notifications.count
    removed = ActionMailer::Base.deliveries.find { |mail| mail.to == [ @tari.email_address ] }
    assert_equal "You were removed from Moyo family", removed.subject

    nyasha = create_user("Nyasha")
    membership = @household.memberships.create!(user: nyasha, role: "member")
    Notification.delete_all
    clear_enqueued_jobs
    post transfer_membership_path(membership)
    fan_out!
    assert_equal "You are now the owner of Moyo family", nyasha.notifications.sole.text
    assert_equal "Nyasha is now the owner of Moyo family", rudo.notifications.sole.text
  end

  test "closing an account sends the person one email" do
    solo = create_user("Solo")
    create_household(user: solo, name: "Solo's")
    sign_in_as solo
    assert_emails 1 do
      post account_closure_path, params: { confirm: "1" }
      perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob)
    end
    assert_equal "Your Dura account is closing", ActionMailer::Base.deliveries.last.subject
  end

  # ---- a person with no household ----

  test "a person who only belongs to a savings group has an inbox, and its lines open the group" do
    group, sisters = mukando_group!
    keeper, tsitsi = sisters["Chipo"], sisters["Tsitsi"]
    start_cycle!(group, keeper)
    cash = location!(group, keeper, keeper, "Chipo's tin")
    contribute!(group, keeper, tsitsi, 0, cash)
    fan_out!
    assert_equal 0, tsitsi.memberships.count

    sign_in_as tsitsi
    get notifications_path
    assert_response :success
    assert_select "#needs-you .notif-t", text: "Sisters circle: an entry is waiting for you to confirm"

    get open_notification_path(tsitsi.notifications.sole)
    assert_redirected_to mukando_confirmations_path
  end

  # ---- the API ----

  test "the API lists the inbox, marks it read, and reads and changes the settings" do
    @token = Session.issue_token!(user: @kuda, name: "Agent").token
    spend!(@household, @groceries, 1_200, user: @tari)
    Loans::Request.call(household: @household, user: @tari, kind: "personal", principal_cents: 10_000, months: 2)
    fan_out!

    list = api(:get, "/notifications")
    assert_response :success
    assert_equal %w[loan_requested spend_recorded], list["data"].map { |line| line["kind"] }.sort
    loan = list["data"].find { |line| line["kind"] == "loan_requested" }
    assert_equal "Tari asked to borrow from the piggy", loan["text"]
    assert_equal true, loan["needs_you"]
    assert_equal "Moyo family", loan["place"]
    assert_match %r{/notifications/\d+/open\z}, loan["url"]
    assert_equal({ "needs_you" => 1, "unread" => true }, list["meta"])
    assert @kuda.notifications.all?(&:unread?), "listing reads nothing"

    assert_equal 2, api(:post, "/notifications/read", params: {})["data"]["read"]
    assert_empty api(:get, "/notifications?unread=1")["data"]
    assert_equal 1, api(:get, "/notifications")["meta"]["needs_you"], "read, and still waiting"

    settings = api(:get, "/notification_settings")["data"]
    assert_equal %w[needs_you money dates shopping coach], settings["categories"].map { |c| c["key"] }
    assert_equal({ "enabled" => true, "from" => "21:00", "to" => "07:00" }, settings["quiet_hours"])
    assert_equal [ { "household_id" => @household.id, "name" => "Moyo family", "level" => "all", "muted_until" => nil } ], settings["households"]

    changed = api(:patch, "/notification_settings", params: { category: "money", spends_over: "20" })["data"]
    assert_equal 2_000, changed["categories"].find { |c| c["key"] == "money" }["spends_over_cents"]
    api(:patch, "/notification_settings", params: { quiet_from: "22:00", quiet_to: "06:30", show_amounts: true })
    assert_equal [ "22:00", "06:30", true ], @kuda.reload.values_at(:quiet_hours_start, :quiet_hours_end, :bill_reminder_show_amounts)
    api(:patch, "/notification_settings", params: { level: "needs_me", household_id: @household.id })
    assert_equal "needs_me", @household.memberships.find_by!(user: @kuda).notifications_level

    [ { category: "security", push: false }, { level: "loud", household_id: @household.id }, { level: "none" },
      { quiet_from: "9pm" }, { category: "money", spends_over: "lots" } ].each do |bad|
      api(:patch, "/notification_settings", params: bad)
      assert_response :bad_request, bad.inspect
    end

    other = create_household(user: create_user("Other"), name: "Not mine")
    api(:patch, "/notification_settings", params: { level: "none", household_id: other.id })
    assert_response :bad_request
    assert_equal "all", other.memberships.first.notifications_level

    get "/api/v1/notifications"
    assert_response :unauthorized
  end

  test "one person's lines and settings are never another's" do
    spend!(@household, @groceries, 1_200, user: @tari)
    fan_out!
    theirs = Session.issue_token!(user: @tari, name: "Tari").token
    assert_empty api(:get, "/notifications", token: theirs)["data"]
    assert_equal 0, api(:post, "/notifications/read", params: { ids: @kuda.notifications.ids }, token: theirs)["data"]["read"]
    assert @kuda.notifications.all?(&:unread?)
  end
end

# `dura notifications`: what each form sends and prints.
class NotificationsCliTest < ActiveSupport::TestCase
  class FakeClient
    attr_reader :requests

    def initialize(responses) = (@responses = responses; @requests = [])
    def get(path, query = {}) = respond("GET", path, query)
    def post(path, body = {}, files: nil) = respond("POST", path, body)
    def patch(path, body = {}) = respond("PATCH", path, body)

    def respond(method, path, payload)
      @requests << [ method, path, payload ]
      @responses.fetch("#{method} #{path}") { raise "unexpected #{method} #{path}" }
    end
  end

  SETTINGS = { "data" => {
    "categories" => [ { "key" => "needs_you", "label" => "Things that need you", "push" => true, "email" => true },
                      { "key" => "money", "label" => "Money on the table", "push" => false, "spends_over_cents" => 2_000 },
                      { "key" => "shopping", "label" => "Shopping lists", "push" => true, "all_lists" => false } ],
    "quiet_hours" => { "enabled" => true, "from" => "21:00", "to" => "07:00" }, "show_amounts" => false, "push_devices" => 1,
    "households" => [ { "household_id" => 9, "name" => "Moyo family", "level" => "all", "muted_until" => nil } ],
    "groups" => [ { "group_id" => 3, "name" => "Sisters circle", "level" => "none" } ] } }.freeze

  setup do
    @dir = Dir.mktmpdir
    @config = Dura::Config.new(File.join(@dir, "config.json"))
    @config.save(token: "dura_x", household_id: 9)
  end

  teardown { FileUtils.remove_entry(@dir) }

  def run_cli(*argv, client:)
    out, err = StringIO.new, StringIO.new
    cli = Dura::CLI.new(argv, out: out, err: err, config: @config)
    cli.instance_variable_set(:@client, client)
    [ cli.run, out.string, err.string ]
  end

  test "the inbox marks what waits, and read marks everything" do
    client = FakeClient.new(
      "GET /notifications" => { "data" => [
        { "text" => "Tari asked to borrow from the piggy", "detail" => "$100.00", "place" => "Moyo family", "needs_you" => true, "unread" => true },
        { "text" => "Tari recorded a spend from Groceries", "detail" => nil, "place" => "Moyo family", "needs_you" => false, "unread" => false } ],
        "meta" => { "needs_you" => 1, "unread" => true } },
      "POST /notifications/read" => { "data" => { "read" => 2 } })
    code, out, err = run_cli("--human", "notifications", client: client)
    assert_equal 0, code, err
    assert_includes out, "! Tari asked to borrow from the piggy  $100.00  (Moyo family)"
    assert_includes out, "  Tari recorded a spend from Groceries  (Moyo family)"
    assert_includes out, "1 waiting for you"

    code, out, = run_cli("--human", "notifications", "read", client: client)
    assert_equal 0, code
    assert_includes out, "2 marked read"
  end

  test "each setting form sends one change" do
    client = FakeClient.new("GET /notification_settings" => SETTINGS, "PATCH /notification_settings" => SETTINGS)
    code, out, err = run_cli("--human", "notifications", "settings", client: client)
    assert_equal 0, code, err
    assert_includes out, "off  money      Money on the table  (spends of 20.00 or more)"
    assert_includes out, "Quiet hours: 21:00 to 07:00"
    assert_includes out, "Sisters circle (savings group 3): none"
    assert_includes out, "Account and security notices are always sent."

    {
      %w[off shopping] => { category: "shopping", push: false },
      %w[on coach] => { category: "coach", push: true },
      %w[spends 20] => { category: "money", spends_over: "20" },
      %w[spends all] => { category: "money", spends_over: "0" },
      %w[lists all] => { category: "shopping", all_lists: true },
      %w[email off] => { category: "needs_you", email: false },
      %w[amounts on] => { show_amounts: true },
      %w[quiet off] => { quiet_hours: false },
      %w[quiet 22:00 06:30] => { quiet_hours: true, quiet_from: "22:00", quiet_to: "06:30" },
      %w[level needs_me] => { level: "needs_me", household_id: 9 },
      %w[level none --group 3] => { level: "none", group_id: "3" }
    }.each do |argv, body|
      code, _out, err = run_cli("--human", "notifications", *argv, client: client)
      assert_equal 0, code, "#{argv.join(" ")}: #{err}"
      assert_equal [ "PATCH", "/notification_settings", body ], client.requests.last, argv.join(" ")
    end

    code, = run_cli("--human", "notifications", "lists", "some", client: client)
    assert_equal 2, code
  end
end
