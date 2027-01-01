require "test_helper"

# Every email uses the Dura layout and ships a plain-text twin with the same link.
class BrandedEmailsTest < ActionMailer::TestCase
  include Rails.application.routes.url_helpers
  setup do
    @household = create_household
    @user = owner_of(@household)
  end

  test "sign-in link email is branded and carries the link in both parts" do
    mail = MagicLinksMailer.sign_in(@user)
    assert_branded mail
    assert_includes html_of(mail), "Sign in to Dura"
    link = mail.text_part.decoded[%r{http://example\.com/magic_link\S+}]
    assert link, "text part has the sign-in link"
    assert_includes html_of(mail), link
    assert_includes html_of(mail), "15 minutes"
  end

  test "Visa linked email is branded and tells them how to sign in" do
    mail = VisaMailer.linked(@user)
    assert_branded mail
    assert_equal [ @user.email_address ], mail.to
    assert_includes html_of(mail), "your Muchiround ID is linked"
    assert_includes mail.text_part.decoded, "Continue with Muchiround ID"
  end

  test "Visa linked email is not sent to a placeholder address" do
    @user.update!(email_address: User.visa_placeholder_email("sub"))
    assert_nil VisaMailer.linked(@user).message.to
  end

  test "password reset email is branded with the expiry" do
    mail = PasswordsMailer.reset(@user)
    assert_branded mail
    assert_includes html_of(mail), "Choose a new password"
    assert_match %r{/passwords/\S+/edit}, mail.text_part.decoded
  end

  test "invite email names the inviter and the household" do
    invitation = @household.invitations.create!(email: "partner@example.test", invited_by: @user)
    mail = InvitationsMailer.invite(invitation)
    assert_branded mail
    assert_includes html_of(mail), "#{@user.display_name} saved you a seat"
    assert_includes html_of(mail), invitation_url(invitation.token, host: "example.com")
    assert_includes mail.text_part.decoded, "7 days"
  end

  test "receipt email lists each line with its envelope and the total" do
    groceries = env(@household, "Groceries")
    scan = @household.receipt_scans.create!(user: @user, source: "email", email_text: "x", status: "ready", merchant: "OK Mart")
    scan.items.create!(name: "Bread", amount_cents: 120, envelope: groceries, position: 0)
    scan.items.create!(name: "Mystery item", amount_cents: 80, position: 1)
    mail = ReceiptsMailer.read(scan)
    assert_branded mail
    html = html_of(mail)
    assert_includes html, "OK Mart is ready to confirm"
    assert_includes html, "to Groceries"
    assert_includes html, "no envelope yet"
    assert_includes html, @household.format_money(200)
    assert_includes mail.text_part.decoded, "- Bread: #{@household.format_money(120)} (to Groceries)"
  end

  test "a failed read says so and still links to the scan" do
    scan = @household.receipt_scans.create!(user: @user, source: "email", email_text: "x", status: "failed", error: "Too blurry to read.")
    mail = ReceiptsMailer.read(scan)
    assert_branded mail
    assert_includes html_of(mail), "We couldn't read that receipt"
    assert_includes html_of(mail), "Too blurry to read."
    assert_includes mail.text_part.decoded, receipt_scan_url(scan, host: "example.com")
  end

  private
    def default_url_options = { host: "example.com" }

    def html_of(mail) = CGI.unescapeHTML(mail.html_part.decoded)

    def assert_branded(mail)
      html = html_of(mail)
      assert_includes html, "http://example.com/email/lockup.png", "brand wordmark"
      assert_includes html, "#5B4FE9", "brand accent"
      assert_match(%r{A <a href="https://kudapara\.com"[^>]*>Kudapara</a> product\.}, html)
      assert_includes html, "prefers-color-scheme:dark"
      assert_no_match(/[\u2013\u2014]/, html + mail.text_part.decoded)
      assert_includes mail.text_part.decoded, "Dura, a shared cash envelope budget"
      # Legal E-1: every email footer links the Terms of Use and Privacy Notice.
      [ "http://example.com/terms", "http://example.com/privacy" ].each do |url|
        assert_includes html, %(href="#{url}"), "html footer links #{url}"
        assert_includes mail.text_part.decoded, url, "text footer links #{url}"
      end
    end
end
