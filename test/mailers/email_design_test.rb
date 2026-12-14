require "test_helper"

# Every mailer preview renders in the new layout: an HTML part and a plain-text
# twin, preview text, the PNG lockup in light and dark, links on the configured
# host, and only Brand colours.
class EmailDesignTest < ActionMailer::TestCase
  setup do
    @household = create_household
    groceries, airtime = env(@household, "Groceries"), env(@household, "Airtime & data")
    cash_in!(@household, { groceries => 12_000, airtime => 3_000 }) # the weekly digest needs some activity
  end

  test "every preview renders both parts in the Dura layout" do
    previews = ActionMailer::Preview.all
    assert_operator previews.size, :>=, 10, "a preview for each mailer"
    previews.each do |preview|
      preview.emails.each do |email|
        mail = preview.call(email)
        name = "#{preview.preview_name}/#{email}"
        assert mail.html_part && mail.text_part, "#{name} has HTML and text parts"
        html = mail.html_part.decoded
        assert_includes html, "http://example.com/email/lockup.png", name
        assert_includes html, "http://example.com/email/lockup-dark.png", name
        assert_match(/display:none;font-size:1px;line-height:1px;max-height:0/, html, "#{name} has preview text")
        assert_no_match(/localhost/, html + mail.text_part.decoded, "#{name} uses the configured host")
        assert_includes mail.text_part.decoded, "http://example.com/terms", name
      end
    end
  end

  test "mailer views name no colour of their own" do
    Dir[Rails.root.join("app/views/*_mailer/*.erb"), Rails.root.join("app/views/layouts/mailer.*.erb")].each do |file|
      assert_no_match(/#\h{6}\b/, File.read(file), "#{file} uses a raw colour; take it from EmailHelper::C (Brand)")
    end
  end

  test "dark mode swaps to Brand's dark values" do
    css = EmailHelper.dark_css
    assert_includes css, ".em-card{background:#{Brand.dark("surface")} !important;"
    assert_includes css, ".em-btn{background:#{Brand.dark("accent")} !important;}"
  end

  test "the bill reminder test message renders with the reminder template" do
    user = owner_of(@household)
    bill = @household.bills.new(name: "ZESA", amount_cents: 40_00, envelope: @household.envelopes.first)
    occurrence = BillOccurrence.new(bill: bill, amount_cents: 40_00, due_on: @household.today + 2)
    mail = BillRemindersMailer.test_message(user, @household, [ occurrence ])
    assert_equal "Test: your Dura bill reminder", mail.subject
    assert_includes mail.html_part.decoded, "Test: your bill reminders"
    assert_includes mail.text_part.decoded, "ZESA"
  end
end
