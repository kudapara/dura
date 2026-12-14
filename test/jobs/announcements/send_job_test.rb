require "test_helper"

class Announcements::SendJobTest < ActiveJob::TestCase
  NAME = AnnouncementsMailer::PRODUCT_UPDATE_2026_12

  setup do
    Rails.cache.clear
    @tendai = create_user("Tendai")
    @rudo = create_user("Rudo")
  end

  teardown { Rails.cache.clear }

  def to(user) = ActionMailer::Base.deliveries.count { it.to == [ user.email_address ] }

  test "everyone who wants news gets it once, however often the job runs" do
    out = create_user("Farai")
    out.unsubscribe_from_news!

    counts = Announcements::SendJob.perform_now(NAME)
    assert_equal 1, to(@tendai)
    assert_equal 1, to(@rudo)
    assert_equal 0, to(out)
    assert_operator counts[:sent], :>=, 2
    assert_equal "Dura has a new look", ActionMailer::Base.deliveries.last.subject

    assert_no_difference -> { ActionMailer::Base.deliveries.size } do
      Announcements::SendJob.perform_now(NAME)
    end
  end

  test "replies go to ANNOUNCEMENTS_REPLY_TO when set, otherwise to the sender" do
    Announcements::SendJob.perform_now(NAME)
    assert_nil ActionMailer::Base.deliveries.last.reply_to

    Rails.cache.clear
    ENV["ANNOUNCEMENTS_REPLY_TO"] = "Kuda <kuda@example.test>"
    Announcements::SendJob.perform_now(NAME)
    assert_equal [ "kuda@example.test" ], ActionMailer::Base.deliveries.last.reply_to
  ensure
    ENV.delete("ANNOUNCEMENTS_REPLY_TO")
  end

  test "one failure does not stop the rest, and that person is retried next time" do
    calls = 0
    original = AnnouncementsMailer.method(:product_update_2026_12)
    AnnouncementsMailer.define_singleton_method(:product_update_2026_12) do |user, **kw|
      calls += 1
      raise "smtp down" if calls == 1
      original.call(user, **kw)
    end
    counts = Announcements::SendJob.perform_now(NAME)
    assert_equal 1, counts[:failed]
    AnnouncementsMailer.singleton_class.send(:remove_method, :product_update_2026_12)

    again = Announcements::SendJob.perform_now(NAME)
    assert_equal 1, again[:sent]
    assert_equal 1, to(@tendai)
    assert_equal 1, to(@rudo)
  ensure
    AnnouncementsMailer.singleton_class.send(:remove_method, :product_update_2026_12) rescue nil
  end

  test "an unknown name is refused" do
    assert_raises(ArgumentError) { Announcements::SendJob.perform_now("destroy_all") }
  end

  test "the migration only sends in production" do
    require Rails.root.join("db/migrate/20261215150000_send_the_redesign_announcement.rb")
    assert_no_enqueued_jobs { SendTheRedesignAnnouncement.new.up }
    Rails.env = "production"
    assert_enqueued_with(job: Announcements::SendJob, args: [ NAME ]) { SendTheRedesignAnnouncement.new.up }
  ensure
    Rails.env = "test"
  end
end
