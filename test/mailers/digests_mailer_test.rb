require "test_helper"

class DigestsMailerTest < ActionMailer::TestCase
  include Rails.application.routes.url_helpers

  setup do
    travel_to Time.utc(2026, 10, 19, 5, 30) # Monday 07:30 in Harare
    @household = create_household(name: "Mutasa home")
    @user = owner_of(@household)
    @monday = Date.new(2026, 10, 19)
    @groceries, @transport = env(@household, "Groceries"), env(@household, "Transport")
    @gas, @airtime = env(@household, "Gas"), env(@household, "Airtime & data")
    cash_in!(@household, { @groceries => 20_000, @transport => 6_000, @airtime => 3_000 })

    last_week = Time.utc(2026, 10, 14, 10)
    spend!(@household, @groceries, 13_000, occurred_at: last_week)    # over the 120 budget
    spend!(@household, @transport, 5_000, occurred_at: last_week)     # 83% of 60: nearly spent
    undone = spend!(@household, @transport, 777, occurred_at: last_week)
    Ledger::Reverse.call(household: @household, user: @user, entry_id: undone.id)
    spend!(@household, @groceries, 4_400, occurred_at: Time.utc(2026, 10, 11, 10)) # the week before: not "last week"
    spend!(@household, @airtime, 500, cash: @groceries)               # this week, borrowed: an IOU
  end

  def weekly = DigestsMailer.weekly(@user, @household, @monday)
  def html_of(mail) = CGI.unescapeHTML(mail.html_part.decoded)

  test "subject, recipient and branding" do
    mail = weekly
    assert_equal "Your week at Mutasa home", mail.subject
    assert_equal [ @user.email_address ], mail.to
    html = html_of(mail)
    assert_includes html, "http://example.com/email/lockup.png"
    assert_match(%r{A <a href="https://kudapara\.com"[^>]*>Kudapara</a> product\.}, html)
    assert_no_match(/[\u2013\u2014]/, html + mail.text_part.decoded)
    assert_includes html, "You're a member of Mutasa home. Weekly summaries go out on Monday mornings."
    assert_includes html, root_url(host: "example.com")
  end

  test "includes this week's insight when there is one, and omits the block when not" do
    assert_no_match(/This week's check-in/, html_of(weekly))
    @household.insights.create!(period_start: @monday - 7, content: "Old news.", generated_at: 1.week.ago)
    assert_no_match(/Old news/, html_of(weekly))

    @household.insights.create!(period_start: @monday, content: "Groceries ran hot this month.", generated_at: Time.current)
    mail = weekly
    assert_includes html_of(mail), "This week's check-in"
    assert_includes html_of(mail), "Groceries ran hot this month."
    assert_includes mail.text_part.decoded, "Groceries ran hot this month."
  end

  test "envelope rows flag over and near budget, and list what needs topping up" do
    mail = weekly
    html, text = html_of(mail), mail.text_part.decoded
    f = ->(c) { @household.format_money(c) }

    assert_includes html, "Over budget"
    assert_includes html, "Nearly spent"
    assert_includes text, "- Groceries: #{f[2_100]} left, #{f[17_400]} of #{f[12_000]} spent (over budget)"
    assert_includes text, "- Transport: #{f[1_000]} left, #{f[5_000]} of #{f[6_000]} spent (nearly spent)"
    assert_includes text, "Needs topping up:\n- Gas: #{f[2_500]}\n"
    assert_includes html, "needs #{f[2_500]} to cover the month"
    assert_includes text, "Cash in envelopes: #{f[2_100 + 1_000 + 3_000]}"
    assert_includes text, "Airtime & data owes Groceries #{f[500]}"
  end

  test "last week's total excludes undone spends and other weeks" do
    text = weekly.text_part.decoded
    assert_includes text, "Last week (12 Oct to 18 Oct): #{@household.format_money(18_000)} spent in 2 spends."
  end

  test "carries List-Unsubscribe headers and a working unsubscribe link for this user only" do
    mail = weekly
    url = mail.text_part.decoded[%r{http://example\.com/digest/unsubscribe\?token=\S+}]
    assert url
    assert_equal "<#{url}>", mail["List-Unsubscribe"].value
    assert_equal "List-Unsubscribe=One-Click", mail["List-Unsubscribe-Post"].value
    assert_includes html_of(mail), url
    token = Rack::Utils.parse_query(URI(url).query)["token"]
    assert_equal @user, User.find_by_token_for(:digest_unsubscribe, token)
  end

  test "caps the envelope list" do
    14.times { |i| @household.envelopes.create!(name: "Extra #{i}", color: Envelope::COLORS.first) }
    assert_includes weekly.text_part.decoded, "and 6 more"
  end

  test "no mail for an opted-out user, a non-member, a pocket or a sample household" do
    @user.unsubscribe_from_digest!
    assert_nil weekly.message.to
    @user.subscribe_to_digest!

    assert_nil DigestsMailer.weekly(create_user("Stranger"), @household, @monday).message.to

    pocket = Users::Pocket.find_or_create_for(@user, like: @household)
    cash_in!(pocket, { pocket.envelopes.first => 100 }, user: @user)
    assert_nil DigestsMailer.weekly(@user, pocket, @monday).message.to

    @household.update!(demo: true)
    assert_nil weekly.message.to
  end
end
