require "test_helper"

class AnnouncementsMailerTest < ActionMailer::TestCase
  include Rails.application.routes.url_helpers

  setup do
    @user = create_user("Tendai")
  end

  def update(user = @user) = AnnouncementsMailer.product_update_2026_10(user, reply_to: "Kuda <kuda@example.test>")
  def html_of(mail) = CGI.unescapeHTML(mail.html_part.decoded)

  test "subject, recipient, reply-to and both parts" do
    mail = update
    assert_equal "You can move your envelopes now", mail.subject
    assert_equal [ @user.email_address ], mail.to
    assert_equal [ "kuda@example.test" ], mail.reply_to
    assert_includes html_of(mail), "Hi Tendai,"
    assert_includes mail.text_part.decoded, "Hi Tendai,"
    assert_includes mail.text_part.decoded, "http://example.com/arrange"
  end

  test "images are absolute URLs to files that exist in public/" do
    srcs = html_of(update).scan(%r{src="(http://example\.com/email/updates/2026-10/[^"]+)"}).flatten
    assert_equal %w[arrange.jpg groups.jpg neat.jpg list.jpg], srcs.map { File.basename(it) }
    srcs.each { |s| assert Rails.root.join("public", URI(s).path.delete_prefix("/")).file?, "missing #{s}" }
    assert_includes html_of(update), "http://example.com/email/lockup.png"
  end

  test "the member who gave the feedback is not named, and house style has no dashes" do
    mail = update
    body = html_of(mail) + mail.text_part.decoded
    assert_includes body, "a member at one of our tables"
    assert_no_match(/[\u2013\u2014]/, body)
    assert_includes body, "You're getting this one-off update because you have a Dura account."
  end

  def redesign(user = @user) = AnnouncementsMailer.product_update_2026_12(user, reply_to: "Kuda <kuda@example.test>")

  test "the redesign update: subject, parts, images that exist, and where things went" do
    mail = redesign
    assert_equal "Dura has a new look", mail.subject
    assert_equal [ @user.email_address ], mail.to
    assert_equal [ "kuda@example.test" ], mail.reply_to
    html, text = html_of(mail), mail.text_part.decoded
    [ html, text ].each do |body|
      assert_includes body, "Hi Tendai,"
      assert_includes body, "Nothing about your money has changed."
      assert_includes body, "the piggy bank"
      assert_includes body, "Settings, then Appearance"
      assert_no_match(/[\u2013\u2014]/, body, "house style: no dashes")
    end
    assert_no_match(/!/, text, "house style: no exclamation marks")
    assert_includes text, "Open my table: http://example.com/"
    srcs = html.scan(%r{src="(http://example\.com/email/updates/2026-12/[^"]+)"}).flatten
    assert_equal %w[table.jpg spend.jpg appearance.jpg], srcs.map { File.basename(it) }
    srcs.each { |s| assert Rails.root.join("public", URI(s).path.delete_prefix("/")).file?, "missing #{s}" }
  end

  test "the redesign update respects the news opt-out" do
    out = create_user("Farai")
    out.unsubscribe_from_news!
    assert_nil redesign(out).message.to
  end

  test "a name is escaped" do
    @user.update_columns(first_name: "<b>Rudo</b>")
    html = update.html_part.decoded
    assert_includes html, "Hi &lt;b&gt;Rudo&lt;/b&gt;,"
  end

  test "recipients are enabled users with a real address; disabled and Visa placeholder users get nothing" do
    disabled = create_user("Gone")
    disabled.update_columns(disabled_at: Time.current)
    visa = create_user("Visa", email: "someone@#{User::VISA_PLACEHOLDER_DOMAIN}")
    ids = AnnouncementsMailer.recipients.map(&:id)
    assert_includes ids, @user.id
    assert_not_includes ids, disabled.id
    assert_not_includes ids, visa.id
    assert_nil update(disabled).message.to
    assert_nil update(visa).message.to
  end

  test "opted-out users are not recipients, and the mailer refuses them at send time" do
    out = create_user("Farai")
    out.unsubscribe_from_news!
    ids = AnnouncementsMailer.recipients.map(&:id)
    assert_includes ids, @user.id
    assert_not_includes ids, out.id
    assert_nil update(out).message.to

    out.subscribe_to_news!
    assert_includes AnnouncementsMailer.recipients.map(&:id), out.id
  end

  test "every part carries a one-click Don't send me Dura news link for this user only (E-8)" do
    mail = update
    url = mail.text_part.decoded[%r{http://example\.com/news/unsubscribe\?token=\S+}]
    assert url, "text part has no news stop link"
    assert_includes mail.text_part.decoded, "Don't send me Dura news: #{url}"
    assert_includes html_of(mail), %(href="#{url}")
    assert_includes html_of(mail), "Don't send me Dura news"
    assert_equal "<#{url}>", mail["List-Unsubscribe"].value
    assert_equal "List-Unsubscribe=One-Click", mail["List-Unsubscribe-Post"].value
    assert_equal @user, User.find_by_token_for(:news_unsubscribe, Rack::Utils.parse_query(URI(url).query)["token"])
  end

  test "every announcement goes through news_mail, so none can ship without the stop link" do
    AnnouncementsMailer.action_methods.each do |action|
      mail = AnnouncementsMailer.public_send(action, @user, reply_to: "k@example.test")
      assert_match %r{/news/unsubscribe\?token=}, mail.text_part.decoded, "#{action} has no stop link"
      assert mail["List-Unsubscribe"], "#{action} has no List-Unsubscribe header"
    end
  end

  test "other emails do not get the news link" do
    household = create_household(name: "Mutasa home")
    owner = owner_of(household)
    cash_in!(household, { env(household, "Groceries") => 1_000 })
    mail = DigestsMailer.weekly(owner, household, household.today.beginning_of_week(:monday))
    assert_no_match %r{news/unsubscribe}, mail.text_part.decoded + mail.html_part.decoded
  end
end
