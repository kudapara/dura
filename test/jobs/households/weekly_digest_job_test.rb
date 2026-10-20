require "test_helper"

# Monday digest: who gets it, who never does, and that it sends once a week.
class Households::WeeklyDigestJobTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  MONDAY_0730_HARARE = Time.utc(2026, 10, 19, 5, 30)

  setup do
    ActionMailer::Base.deliveries.clear
    travel_to MONDAY_0730_HARARE
    @household = create_household(name: "Mutasa home")
    @kuda = owner_of(@household)
    @rudo = create_user("Rudo")
    @household.memberships.create!(user: @rudo, role: "member")
    cash_in!(@household, { env(@household, "Groceries") => 5_000 })
  end

  def run_digest(household = @household) = Households::WeeklyDigestJob.perform_now(household.id)

  def delivered_for(household = @household)
    ActionMailer::Base.deliveries.clear
    perform_enqueued_jobs { run_digest(household) }
    ActionMailer::Base.deliveries.select { |m| m.subject == "Your week at #{household.name}" }
  end

  test "every subscribed member of a shared household gets one email" do
    assert_equal [ @kuda.email_address, @rudo.email_address ].sort, delivered_for.flat_map(&:to).sort
    assert_equal 2, @household.weekly_digests.where(period_start: Date.new(2026, 10, 19)).count
  end

  test "running the job twice in the same week sends once per member" do
    assert_enqueued_emails(2) { run_digest }
    assert_no_enqueued_emails { run_digest }
    travel 30.minutes
    assert_no_enqueued_emails { run_digest }
  end

  test "next Monday sends again" do
    assert_enqueued_emails(2) { run_digest }
    travel 7.days
    assert_enqueued_emails(2) { run_digest }
  end

  test "opted-out, disabled and Visa placeholder users get nothing" do
    @rudo.unsubscribe_from_digest!
    assert_enqueued_emails(1) { run_digest }
    assert_equal [ @kuda.email_address ], WeeklyDigest.pluck(:user_id).map { |id| User.find(id).email_address }

    WeeklyDigest.delete_all
    @kuda.update!(disabled_at: Time.current)
    assert_no_enqueued_emails { run_digest }

    WeeklyDigest.delete_all
    @kuda.update!(disabled_at: nil, email_address: User.visa_placeholder_email("sub-1"))
    assert_no_enqueued_emails { run_digest }
  end

  test "the mailer itself refuses an opted-out user (unsubscribed after the job ran)" do
    run_digest
    @rudo.unsubscribe_from_digest!
    perform_enqueued_jobs
    assert_equal [ @kuda.email_address ], ActionMailer::Base.deliveries.flat_map(&:to)
  end

  test "sample households never send" do
    @household.update!(demo: true)
    assert_no_enqueued_emails { run_digest }
    assert_empty WeeklyDigest.all
  end

  test "households with no entries send nothing" do
    empty = create_household(name: "Empty")
    assert_no_enqueued_emails { run_digest(empty) }
  end

  test "a private pocket never sends and its data never appears in the household digest" do
    pocket = Users::Pocket.find_or_create_for(@kuda, like: @household)
    pocket.envelopes.find_by!(name: Users::Pocket::ENVELOPE_NAME).update!(name: "Secret stash")
    cash_in!(pocket, { pocket.envelopes.find_by!(name: "Secret stash") => 77_700 }, user: @kuda)

    assert_no_enqueued_emails { run_digest(pocket) }
    assert_empty pocket.weekly_digests

    mails = delivered_for
    assert_equal 2, mails.size
    mails.each do |mail|
      body = mail.html_part.decoded + mail.text_part.decoded
      assert_no_match(/Secret stash|777\.00|#{Household::POCKET_NAME}\b/, body)
    end
  end

  test "a member of two households gets one email per household with only that household's data" do
    other = create_household(user: @kuda, name: "Gran's house", envelopes: [ "School", "Fun money" ])
    cash_in!(other, { env(other, "School") => 1_000 })

    home = delivered_for(@household).find { |m| m.to == [ @kuda.email_address ] }
    gran = delivered_for(other).find { |m| m.to == [ @kuda.email_address ] }
    assert home && gran

    home_body = home.text_part.decoded
    gran_body = gran.text_part.decoded
    assert_includes home_body, "Groceries"
    assert_no_match(/School|Fun money|Gran/, home_body)
    assert_includes gran_body, "School"
    assert_no_match(/Groceries|Mutasa/, gran_body)
  end

  test "the insight is still written when nobody gets an email" do
    [ @kuda, @rudo ].each(&:unsubscribe_from_digest!)
    calls = []
    original = Coach::WeeklyInsightJob.method(:perform_now)
    Coach::WeeklyInsightJob.define_singleton_method(:perform_now) { |id| calls << id }
    begin
      assert_no_enqueued_emails { run_digest }
    ensure
      Coach::WeeklyInsightJob.define_singleton_method(:perform_now, original)
    end
    assert_equal [ @household.id ], calls
  end
end

class Coach::WeeklyInsightSchedulerJobTest < ActiveSupport::TestCase
  setup do
    @harare = create_household(name: "Harare")
    @london = create_household(name: "London")
    @london.update!(time_zone: "Europe/London")
  end

  def scheduled_ids(now)
    clear_enqueued_jobs
    Coach::WeeklyInsightSchedulerJob.perform_now(now: now)
    enqueued_jobs.select { |j| j["job_class"] == "Households::WeeklyDigestJob" }.map { |j| j["arguments"].first }
  end

  test "enqueues the digest job only on Monday 07:xx household-local time" do
    assert_equal [ @harare.id ], scheduled_ids(Time.utc(2026, 10, 19, 5, 0))   # 07:00 Harare, 06:00 London
    assert_equal [ @harare.id ], scheduled_ids(Time.utc(2026, 10, 19, 5, 59))
    assert_equal [ @london.id ], scheduled_ids(Time.utc(2026, 10, 19, 6, 30))  # 08:30 Harare, 07:30 London
    assert_empty scheduled_ids(Time.utc(2026, 10, 19, 4, 59))
    assert_empty scheduled_ids(Time.utc(2026, 10, 20, 5, 30))                  # Tuesday
    assert_empty scheduled_ids(Time.utc(2026, 10, 18, 5, 30))                  # Sunday
  end

  test "sample households are never scheduled" do
    @harare.update!(demo: true)
    assert_empty scheduled_ids(Time.utc(2026, 10, 19, 5, 30))
  end
end
