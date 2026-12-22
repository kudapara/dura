require "test_helper"

# Legal E-1: the Terms of Use and the Privacy Notice, public at /terms and
# /privacy, with Legal's words unchanged, and linked from every place people
# meet them (landing footer, sign-up, Settings, the consent screen, emails).
class LegalPagesTest < ActionDispatch::IntegrationTest
  test "terms are public and show the version, the date and the text" do
    get terms_path
    assert_response :success
    assert_select "h1", { count: 1, text: "Dura Terms of Use" }
    assert_select ".legal-head p", "Version 1.1. Last updated #{LegalDocument.find("terms").last_updated}."
    assert_select "h2#section-4-money-records-only", "4. Money records only"
    assert_select "strong", "Dura keeps records. It does not handle money."
    assert_includes response.body, "If any one member of a household has turned on AI"
    assert_select "a[href='mailto:privacy@muchiround.com']"
    assert_select "link[rel=canonical][href=?]", terms_url
    assert_select ".toc a", 15
    # Headings carry their own numbers: no second marker from an <ol>.
    assert_select ".toc ol", 0
    assert_select ".toc-numbered ul li a", text: /\A1\. /
  end

  test "privacy notice is public and shows the version, the date and the text" do
    get privacy_path
    assert_response :success
    assert_select "h1", { count: 1, text: "Dura Privacy Notice" }
    assert_select ".legal-head p", "Version #{Consent::PRIVACY_VERSION}. Last updated #{LegalDocument.find("privacy").last_updated}."
    assert_select "h2#section-6-who-sees-your-information"
    assert_select "li strong", "Hetzner"
    assert_select "table", 2
    assert_select "th", "Our reason"
    assert_includes response.body, "OpenRouter"
    assert_select "link[rel=canonical][href=?]", privacy_url
  end

  test "privacy notice leaves out the GDPR inserts" do
    get privacy_path
    [ "United Kingdom", "European Union or", "GDPR" ].each do |text|
      assert_not_includes response.body, text
    end
  end

  test "every word of Legal's text is on the page, in order" do
    LegalDocument.all.each do |doc|
      get public_send(:"#{doc.slug}_path")
      page = css_select(".legal-head, .legal-text").map(&:text).join
      expected = doc.text.lines.reject { it.match?(/\A\|[-|]+\|\s*\z/) }
        .map { it.sub(/\A#+ /, "").sub(/\A\s*- /, "").delete("*|") }.join
      assert_equal expected.gsub(/\s+/, ""), page.gsub(/\s+/, ""), doc.slug
    end
  end

  test "the page version is the one people agree to" do
    assert_equal Consent::TERMS_VERSION, LegalDocument.find("terms").version
    assert_equal Consent::PRIVACY_VERSION, LegalDocument.find("privacy").version
    LegalDocument.all.each { assert_equal it.expected_version, it.version, it.slug }
    assert_includes Consent.text[:core][:checkbox], "Privacy Notice (version #{Consent::PRIVACY_VERSION})"
    assert_includes Consent.text[:core][:terms_line], "Terms of Use (version #{Consent::TERMS_VERSION})"
  end

  # Legal 4.13 C: each document has its own date (Terms 1.1 and Privacy 1.2
  # both go live with savings groups).
  test "each document has its own last-updated date" do
    LegalDocument.all.each { assert_match(/\A\d{1,2} [A-Z][a-z]+ 2026\z/, it.last_updated, it.slug) }
    LegalDocument.all.each { assert_not_includes it.text, LegalDocument::DATE_PLACEHOLDER, it.slug }
  end

  # Version 1.1 (household loans, M-1): the P-1..P-9 changes are on the page.
  test "privacy notice version 1.1 covers loans from the piggy" do
    get privacy_path
    assert_includes response.body, "Version 1.1 added loans from your household piggy."
    assert_select "li strong", "Loans from the piggy."
    assert_includes response.body, "your household sees the loan and your repayments, but still not your pocket"
    assert_includes response.body, "Household records (including loans from the piggy, bills, expected income and goal dates)"
    assert_includes response.body, "loans from its piggy that you asked for, approved or repaid"
  end

  # Mukando rulings 5.1 and 5.2 (with the 5.9 edits): Privacy 1.2 and Terms 1.1.
  test "privacy notice 1.2 and terms 1.1 cover savings groups" do
    get privacy_path
    assert_includes response.body, "Version 1.2 added savings groups (mukando)."
    assert_select "h2#section-6a-savings-groups-mukando", "6A. Savings groups (mukando)"
    assert_select "li strong", "Members' own tools."
    assert_includes response.body, "Dura never sends group records to AI,"
    assert_includes response.body, "Savings groups never use Dura&#39;s AI."
    assert_not_includes response.body, "Group records are never sent to AI."
    get terms_path
    assert_includes response.body, "4.8 <strong>Keepers and members of a savings group.</strong>"
    assert_includes response.body, "Use what you see about other members only for the group&#39;s affairs, including in any tool you connect to Dura."
    assert_includes response.body, "including a family member or a savings group"
  end

  # Legal (2026-12-14): Privacy 1.5 describes shopping lists and the coach reading them.
  test "privacy notice 1.5 covers shopping lists and the coach reading them" do
    get privacy_path
    assert_includes response.body, "What changed in version 1.5:"
    assert_select "li strong", "Shopping lists."
    assert_includes response.body, "items for a shopping list"
  end

  # Kuda (2026-12-20): Privacy 1.6. What a household trusts Dura with, the
  # coach may use; what the household buys item by item is described; the
  # pocket, addresses, account IDs and savings groups stay out.
  # Kuda (2026-12-21): Privacy 1.7. The notifications list, what reaches a
  # phone, how long it is kept and how to control it.
  # Kuda (2026-12-22): Privacy 1.8. Dates, savings groups, the coach's
  # mid-week note, account and security notices, the waiting email and the
  # cookie that remembers which accounts signed in on a browser.
  test "privacy notice 1.8 covers group notifications, security notices, the waiting email and the new cookie" do
    get privacy_path
    assert_includes response.body, "Version 1.8"
    assert_includes response.body, "What changed in version 1.8:"
    assert_includes response.body, "never an amount, a balance or another member&#39;s name"
    assert_includes response.body, "A group never emails you except to invite you."
    assert_includes response.body, "These cannot be switched off, though you can still object (section 10)"
    assert_includes response.body, "It holds only the Dura account ids that signed in there"
    assert_includes response.body, "A second cookie remembers which accounts have signed in on this browser"
    assert_includes response.body, "One email when a loan request or a loan payment has waited a day for your answer"
    assert_includes response.body, "most weeks it says nothing"
  end

  test "privacy notice 1.7 covers the notifications list, what a push shows and how long it is kept" do
    get privacy_path
    assert_includes response.body, "What changed in version 1.7:"
    assert_select "li strong", "Notifications."
    assert_includes response.body, "Dura does not store the words of a notification"
    assert_includes response.body, "no amounts unless you switch amounts on"
    assert_includes response.body, "You are never told about anything in someone else&#39;s private pocket."
    assert_includes response.body, "90 days, then deleted."
    assert_includes response.body, "push address and keys are stored encrypted"
    assert_includes response.body, "choose which notifications reach your phone"
  end

  test "privacy notice 1.6 covers what you buy item by item and the coach using any household record" do
    get privacy_path
    assert_includes response.body, "What changed in version 1.6:"
    assert_select "li strong", "What you buy, item by item."
    assert_select "li strong", "Keeping your list of items tidy."
    assert_includes response.body, "can use any of the records your household keeps in Dura"
    assert_includes response.body, "and the names of the things your household already buys"
    assert_includes response.body, "never receives anything from a member&#39;s private pocket"
    assert_includes response.body, "Savings groups never use Dura&#39;s AI."
    assert_not_includes response.body, "never in the weekly check-in"
  end

  # Legal (2026-12-14): Privacy 1.4 says the coach can draft a change you confirm.
  test "privacy notice 1.4 says the coach drafts a change you confirm" do
    get privacy_path
    assert_includes response.body, "What changed in version 1.4:"
    assert_includes response.body, "It never changes your records on its own"
    assert_includes response.body, "nothing changes until you check the card and tap Confirm"
    assert_not_includes response.body, "Nothing it says changes your records."
  end

  # Legal D2 (2026-12-11): Privacy 1.3 covers bills, reminders, push and the calendar link.
  test "privacy notice 1.3 covers bills, reminders, push and the calendar link" do
    get privacy_path
    assert_includes response.body, "What changed in version 1.3:"
    assert_includes response.body, "Reminders, notifications and calendar links are yours to control."
    assert_select "li strong", "Bills and plans."
    assert_select "li strong", "Bill reminders and notifications on a device."
    assert_select "li strong", "Your calendar link."
    assert_includes response.body, "Bill reminders by email, and by push if you allow it"
    assert_includes response.body, "A private calendar of bill due dates, if you ask for one"
    assert_includes response.body, "Bill reminders and push subscriptions"
    assert_includes response.body, "Push notifications and calendar links can leave your country too."
  end

  test "a signed-in person who has not agreed yet can still read them" do
    user = create_user("Rudo", consent: false)
    sign_in_as user
    get root_path
    assert_redirected_to consent_path
    get terms_path
    assert_response :success
    get privacy_path
    assert_response :success
    get consent_path
    assert_select "a[href=?]", terms_path
    assert_select "a[href=?]", privacy_path
  end

  test "landing footer, sign-up and Settings link to both" do
    get root_path
    assert_select "footer a[href=?]", terms_path
    assert_select "footer a[href=?]", privacy_path

    get new_registration_path
    assert_select "#legal-accept", "By continuing you accept the Terms of Use and Privacy Notice."
    assert_select "#legal-accept a[href=?]", terms_path
    assert_select "#legal-accept a[href=?]", privacy_path

    household = create_household
    sign_in_with_household owner_of(household), household
    get settings_section_path("privacy")
    assert_select "#legal-links a[href=?]", terms_path
    assert_select "#legal-links a[href=?]", privacy_path
  end

  test "sitemap and llms.txt list both" do
    get sitemap_path(format: :xml)
    assert_includes response.body, "<loc>#{terms_url}</loc>"
    assert_includes response.body, "<loc>#{privacy_url}</loc>"
    get "/llms.txt"
    assert_includes response.body, "[Terms of Use](#{terms_url})"
    assert_includes response.body, "[Privacy Notice](#{privacy_url})"
  end

  test "unknown legal document is a 404" do
    assert_raises(ActiveRecord::RecordNotFound) { LegalDocument.find("cookies") }
  end
end
