require "test_helper"

# The private .ics feed: a signed token per membership, bills as all-day
# events, amounts only when asked, and revoking kills every old URL.
class CalendarFeedTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 11, 10)
    @household = create_household(name: "Moyo family")
    @kuda = owner_of(@household)
    @groceries = env(@household, "Groceries")
    @rent = @household.bills.create!(name: "Rent", amount_cents: 30_000, due_on: Date.new(2026, 12, 20),
      repeat: "monthly", envelope: @groceries, created_by: @kuda)
    @membership = @household.memberships.find_by!(user: @kuda)
    @membership.regenerate_calendar_feed_token!
  end

  teardown { travel_back }

  def feed_url(membership = @membership)
    "/calendar/#{membership.calendar_feed_token_param}.ics"
  end

  test "the feed is a real iCalendar of the household's bills, titles only by default" do
    get feed_url

    assert_response :success
    assert_equal "text/calendar", response.media_type
    assert_includes response.body, "BEGIN:VCALENDAR"
    assert_includes response.body, "SUMMARY:Rent"
    assert_includes response.body, "DTSTART;VALUE=DATE:20261220"
    assert_match(/UID:bill-occurrence-\d+@dura\.muchiround\.com/, response.body)
    assert_not_includes response.body, "300"
    assert_not_includes response.body, "$"
  end

  test "amounts are the person's own opt-in" do
    @membership.update!(calendar_show_amounts: true)
    get feed_url
    assert_includes response.body, "Rent · $300 due"

    @membership.update!(calendar_show_amounts: false)
    get feed_url
    assert_not_includes response.body, "$300"
  end

  test "revoking kills every old URL; rotating makes a new one" do
    old = feed_url
    get old
    assert_response :success

    @membership.revoke_calendar_feed!
    get old
    assert_response :not_found

    @membership.regenerate_calendar_feed_token!
    get feed_url
    assert_response :success
  end

  test "a tampered token is a 404, and the feed never carries another household's bills" do
    other = create_household(name: "Other family")
    other.bills.create!(name: "Other rent", amount_cents: 1_000, due_on: Date.new(2026, 12, 20),
      repeat: "none", envelope: env(other, "Groceries"), created_by: owner_of(other))

    get feed_url
    assert_response :success
    assert_not_includes response.body, "Other rent"

    get feed_url + "x"
    assert_response :not_found
  end

  test "no token, no feed" do
    get "/calendar/"
    assert_response :not_found
  end
end
