require "application_system_test_case"

# F3, a mukando month, in a phone-sized browser (tmp/BRIEF.md S2, M9, M13,
# M14): Chipo starts a group, invites Tsitsi, who is new to Dura and joins
# from the emailed link without making a household; Chipo adds where the
# money is kept, starts the cycle (a loan charge, so the T-5 tick), records
# each payment and the payout from the Record sheet; Tsitsi confirms hers
# and the pot she received.
class MukandoMonthTest < ApplicationSystemTestCase
  include ActionMailer::TestHelper

  setup do
    travel_to Time.zone.local(2026, 11, 10, 12)
    @chipo = create_user("Chipo")
    @chipo.update!(tour_seen_at: Time.current)
    @household = create_household(user: @chipo, name: "Chipo's home")
  end

  teardown { travel_back }

  test "start a group, invite a new Dura user, start the cycle, record a month and confirm it" do
    using_session(:chipo) do
      sign_in_through_ui @chipo
      open_menu_item("#mukando-entry")
      assert_selector "h1", text: "Mukando"
      assert_selector "#mukando-footer", text: "Dura never holds or moves it."
      click_on "Start a group"
      fill_in "Group name", with: "Sisters circle"
      select "1", from: "Pay-in day each month"
      assert_button "Next", disabled: true
      find("label.tick").click
      click_on "Next"
      assert_selector "h1", text: "Start Sisters circle"
      assert_button "Agree and start the group", disabled: true
      find("label[for=group_consent]").click
      click_on "Agree and start the group"
      assert_text "Sisters circle is ready. Invite the members next."

      click_on "Members & invites"
      fill_in "Their email address", with: "tsitsi@example.com"
      click_on "Send invite"
      assert_text "Invite sent to tsitsi@example.com"
      assert_selector "#mk-invites", text: "tsitsi@example.com"
    end

    mail = ActionMailer::Base.deliveries.last
    assert_equal "Chipo invited you to Sisters circle on Dura", mail.subject
    link = mail.text_part.body.to_s[%r{http://\S+/mukando/join/\S+}]
    assert link, "the invite email carries the join link"

    using_session(:tsitsi) do
      visit URI(link).path
      assert_selector "h1", text: "Chipo invited you to Sisters circle"
      fill_in "Your first name", with: "Tsitsi"
      click_on "Continue"
      # A brand-new Dura user: the core agreement first, then the group's.
      assert_current_path consent_path
      check "core"
      click_on Consent.text[:core][:button]
      assert_selector "h1", text: "Join Sisters circle"
      assert_text "Dura never sends group records to AI."
      assert_button "Agree and join", disabled: true
      find("label[for=group_consent]").click
      click_on "Agree and join"
      assert_text "Welcome to Sisters circle."
      assert_selector "#mukando-footer"
    end
    tsitsi = User.find_by!(email_address: "tsitsi@example.com")
    assert tsitsi.memberships.none?, "joining makes no household"

    using_session(:chipo) do
      visit mukando_root_path
      click_on "Sisters circle"
      # Where the money is kept, from the Record sheet.
      click_on "Record"
      within("#sheet") do
        click_on "Add where money is kept"
        fill_in "Name it", with: "Chipo cash"
        click_on "Add it"
      end
      assert_text "Added Chipo cash."

      click_on "Set the rules"
      fill_in "Each month, each member pays the recipient", with: "100"
      fill_in "and puts into the savings pool (0 for none)", with: "20"
      fill_in "Charge on loans from the pool (% of the amount, charged once)", with: "10"
      select "November 2026 (pay-in on 1 Nov 2026)", from: "First month"
      select "Month 1", from: "Tsitsi"
      select "Month 2", from: "Chipo"
      click_on "Check the rules"
      assert_selector "#mk-rules-plain li", text: "Loans from the pool: 10% of the amount borrowed, charged once, repaid by the end of the cycle."
      assert_selector "#mk-charge-note", text: "Zimbabwe's law limits interest on any loan"
      assert_button "Start the cycle", disabled: true
      find("label.tick").click
      click_on "Start the cycle"
      assert_text "The cycle has started."
      assert_selector "#mk-this-month h2", text: "This month: Month 1 (1 Nov 2026)"
      assert_selector "#mk-this-month .kv", text: /Pot goes to\s*Tsitsi/

      %w[Tsitsi Chipo].each do |name|
        click_on "Record"
        within("#sheet") do
          click_on "Someone paid in"
          select name, from: "Who paid?"
          select "Chipo cash (cash, held by Chipo)", from: "Where is the money now?"
          click_on "Record it"
        end
        assert_text "Recorded $120.00 from #{name}."
      end
      # Chipo recorded her own: it counts at once. Tsitsi's waits for her.
      assert_selector "#mk-this-month li.paid", text: "Chipo"
      assert_selector "#mk-this-month li.missing", text: /Tsitsi\s*\$120\.00 waiting for confirmation/
      assert_selector "#mk-pool .kv.total", text: "$120.00"
    end

    using_session(:tsitsi) do
      visit mukando_confirmations_path
      within(".mk-confirm", text: "Tsitsi paid in for month 1") { click_on "Yes, that's right" }
      assert_text "Confirmed: Tsitsi paid in for month 1."
      assert_selector "#mk-all-done"
    end

    using_session(:chipo) do
      visit mukando_root_path
      click_on "Sisters circle"
      assert_selector "#mk-this-month .kv", text: /Pot so far \(confirmed\)\s*\$200\.00/
      assert_no_selector "#mk-this-month li.missing"
      click_on "Record"
      within("#sheet") do
        click_on "The pot was paid out"
        assert_text "Month 1's pot has $200.00 confirmed and not yet paid out."
        select "Chipo cash (cash, held by Chipo)", from: "From where?"
        click_on "Record it"
      end
      assert_text "Recorded the $200.00 payout to Tsitsi. It counts once Tsitsi confirms it."
    end

    using_session(:tsitsi) do
      visit mukando_root_path
      within("#mukando-notice") { assert_text "1 entry waits for you to confirm." }
      click_on "Sisters circle"
      within("#mk-waiting") { click_on "Yes, that's right" }
      assert_text "Confirmed: Payout to Tsitsi for month 1."
      assert_selector "#mk-position .kv", text: /I received\s*\$200\.00/
      assert_selector "#mk-pool .kv.total", text: "$40.00"
    end
  end
end
