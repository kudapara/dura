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
    assert_includes html_of(update), "http://example.com/email/mark.png"
  end

  test "the member who gave the feedback is not named, and house style has no dashes" do
    mail = update
    body = html_of(mail) + mail.text_part.decoded
    assert_includes body, "a member at one of our tables"
    assert_no_match(/[\u2013\u2014]/, body)
    assert_includes body, "Don't want news like this? Reply and say so."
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
end
