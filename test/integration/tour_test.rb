require "test_helper"

class TourTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
    sign_in_as @user
  end

  def tour = Tour.new(@user.reload)

  def do_everything!
    cash_in!(@household, { @groceries => 5_000, @transport => 2_000 })
    spend!(@household, @groceries, 500)
    Ledger::MoveCash.call(household: @household, user: @user, from_id: @transport.id, to_id: @groceries.id, amount_cents: 100)
    Ledger::ReconcileCount.call(household: @household, user: @user, envelope_id: @transport.id, counted_cents: 1_900)
    @household.receipt_scans.create!(user: @user, source: "camera", email_text: "x")
    @household.coach_messages.create!(user: @user, role: "user", content: "How am I doing?")
  end

  test "a new member gets the welcome and the checklist; it ticks off from real actions" do
    get root_path
    assert_select "[data-controller=welcome]"
    assert_select "#tour .tour-steps li", 6
    assert_select "#tour .tour-ring[aria-label=?]", "0 of 6 done"
    assert_select "#tour li.next .t", text: /Put cash in/
    assert_select "[data-controller=autoload]", 0, "the welcome replaces the auto-opened sheet"

    cash_in!(@household, { @groceries => 5_000 })
    get tour_path
    assert_select ".tour-ring[aria-label=?]", "1 of 6 done"
    assert_select ".tour-done", text: /Done: Put cash in/
    assert_select ".tour-steps li", 5, "done steps fold into one line"
    assert_select "li.next .t", text: /Record a spend/
    assert_select "li.next a.btn.pri[href='#{new_spend_path}'][data-turbo-frame=sheet]"
  end

  test "the welcome shows once" do
    post seen_tour_path
    assert_response :no_content
    get root_path
    assert_select "[data-controller=welcome]", 0
    assert_select "#tour .tour-steps", 1, "the checklist stays until done or hidden"
  end

  test "finishing all six earns the sticker once, then it can be stuck on the table" do
    do_everything!
    assert tour.complete?

    perform_enqueued_jobs(only: Gamification::EvaluateJob) do
      get root_path
    end
    assert_select ".tour-won[data-controller=sticker][data-sticker-key-value='dura-sticker-#{@user.id}']"
    assert_select ".tour-won #tour-title", text: "You earned the Table ready stamp."
    assert @user.reload.tour_completed_at
    assert @household.stamps.exists?(key: "table_ready"), "the sticker joins the household's stamps"

    assert_no_enqueued_jobs(only: Gamification::EvaluateJob) { get root_path }
    assert_select ".tour-won", 1, "stays until stuck on the table"

    post dismiss_tour_path
    assert_redirected_to root_path
    get root_path
    assert_select "#tour", 0
    assert_select "#stamps .stamps-dots i.on", minimum: 1
    get stamps_path
    assert_select ".stamp-row.got .t", text: /Table ready/
  end

  test "completing via the checklist frame also awards it" do
    do_everything!
    assert_enqueued_with(job: Gamification::EvaluateJob) { get tour_path }
    assert_select ".tour-won"
    assert @user.reload.tour_completed_at
  end

  test "hiding the checklist early, then restarting from Settings" do
    post dismiss_tour_path
    get root_path
    assert_select "#tour", 0

    get settings_section_path("help")
    assert_select "#tour-settings", text: /0 of 6 done/
    post restart_tour_path
    get root_path
    assert_select "[data-controller=welcome]"
    assert_select "#tour .tour-steps"
  end

  test "only this person's actions count, and never the sample household" do
    partner = create_user("Rudo")
    @household.memberships.create!(user: partner, role: "member")
    cash_in!(@household, { @groceries => 5_000 }, user: partner)
    assert_equal 0, tour.done_count

    demo = Households::DemoBuilder.call(user: @user)
    assert demo.entries.where(created_by: @user).exists?
    assert_equal 0, tour.done_count, "sample data is pre-filled in your name"

    sign_in_with_household(@user, demo)
    get root_path
    assert_select "#tour", 0
    assert_select "[data-controller=welcome]", 0
  end

  test "an allowance landing in your private pocket doesn't tick off your cash-in" do
    partner = create_user("Rudo")
    @household.memberships.create!(user: partner, role: "member")
    cash_in!(@household, { @groceries => 5_000 }, user: partner)
    Ledger::PayAllowance.call(household: @household, user: partner, recipient_id: @user.id, amount_cents: 1_000,
      cash_envelope_id: @groceries.id)
    assert @user.reload.pocket.entries.where(kind: "cash_in", created_by: @user).exists?
    assert_equal 0, tour.done_count
  end

  test "people who were already using Dura skip it (migration backfill)" do
    @user.update!(tour_seen_at: 1.day.ago, tour_dismissed_at: 1.day.ago)
    get root_path
    assert_select "[data-controller=welcome]", 0
    assert_select "#tour", 0
  end

  test "after a redesign, someone who already knew Dura is shown around once" do
    do_everything!
    @user.update!(tour_version: 1, tour_seen_at: nil, tour_dismissed_at: 1.day.ago, tour_completed_at: 1.day.ago)
    assert tour.refresher?

    get root_path
    assert_select "[data-controller=welcome]", 1
    steps = JSON.parse(css_select("[data-controller=welcome]").first["data-welcome-steps-value"])
    assert_match(/Dura has a new look/, steps.first["title"])
    assert_equal %w[[data-tour='plan'] [data-tour='money'] [data-tour='you']], steps.last(3).map { it["target"] }
    assert steps.none? { it["last"] }, "the refresher does not open cash in at the end"
    steps.filter_map { it["target"] }.each { |t| assert_select t, { minimum: 1 }, "no #{t} to point at" }
    assert_select "#tour", 0, "the finished checklist and its sticker do not come back"

    post seen_tour_path
    assert_equal Tour::VERSION, @user.reload.tour_version
    get root_path
    assert_select "[data-controller=welcome]", 0
  end

  test "a new account starts on the current tour and gets the first-time welcome" do
    assert_equal Tour::VERSION, @user.tour_version
    assert_not tour.refresher?
    get root_path
    steps = JSON.parse(css_select("[data-controller=welcome]").first["data-welcome-steps-value"])
    assert_match(/Welcome to your table/, steps.first["title"])
    assert steps.last["last"]
  end

  test "restarting the tour from settings replays the first-time welcome, not the refresher" do
    post seen_tour_path
    tour.restart!
    assert_not tour.refresher?
    assert tour.welcome?
  end

  test "the tour endpoints need a signed-in member" do
    sign_out
    post seen_tour_path
    assert_redirected_to new_session_path
  end

  test "the home screen card waits until the member is two steps in" do
    get root_path
    assert_select ".install-card", 0, "not during the welcome"
    post seen_tour_path
    get root_path
    assert_select ".install-card", 0, "not before any real use"

    cash_in!(@household, { @groceries => 5_000 })
    spend!(@household, @groceries, 500)
    get root_path
    assert_select ".install-card[hidden][data-install-mode-value=card]", 1
    assert_select ".install-card ol.install-ios[hidden] li", 3
  end

  test "settings always offers the install panel" do
    get settings_section_path("install")
    assert_select "#install[data-controller=install] [data-install-target=action][hidden]"
  end
end
