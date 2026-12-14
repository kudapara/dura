require "application_system_test_case"

# Loans from the piggy, end to end in a phone-sized browser (tmp/BRIEF.md S2):
# ask, approve live from the other phone, repay at the pocket's cash-in with
# Fill to budget covering the loan first, and a joint loan's row in the
# household cash-in.
class PiggyLoansTest < ApplicationSystemTestCase
  RATE_WARNING = "That's about {apr} a year. Zimbabwe's law limits interest on any loan, even between family, " \
    "to 5% a year at present. Interest above that can't be enforced, and the borrower can claim back what was " \
    "paid above it for two years. You can still go ahead: the rate is your household's own agreement. " \
    "Dura doesn't set or advise on rates."

  setup do
    @household = create_household(user: create_user("Rudo"), name: "Moyo family", goal_cents: 300_000)
    @rudo = owner_of(@household)
    @tendai = create_user("Tendai")
    @household.memberships.create!(user: @tendai, role: "member")
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @household.piggy => 250_000, @groceries => 20_000 })
  end

  teardown { travel_back }

  test "ask to borrow with a live preview, approved on the other phone, repaid from the pocket's cash-in" do
    using_session(:tendai) do
      sign_in_through_ui @tendai
      find("#piggy_card").click
      within("#sheet") { click_on "Lend from the piggy" }
      within "#sheet" do
        assert_text "Nothing leaves the piggy until another member approves"
        pick_chip "Me, to my pocket"
        fill_in "How much?", with: "2000"
        fill_in "What for? (optional)", with: "Phone"
        fill_in "Months to repay", with: "12"
        assert_selector "[data-loan-form-target=rateOut]", text: "0% (no interest)"
        # Over the piggy's cash: said under the amount, and the button waits.
        fill_in "How much?", with: "2600"
        assert_selector "#loan_amount_over", text: "The piggy has $2,500.00 in cash"
        assert_button "Ask to borrow", disabled: true
        fill_in "How much?", with: "2000"
        assert_no_selector "#loan_amount_over", visible: true
        assert_button "Ask to borrow", disabled: false
        assert_no_text "Amount paid to borrower"
        # Interest is optional, and can be taken off again.
        find("summary", text: "Add interest (optional)").click
        fill_in "Interest rate, flat (% of the amount, charged once)", with: "25"
        click_on "No interest (0%)"
        assert_selector "[data-loan-form-target=total]", text: "$2,000.00"
        assert_no_field "Interest rate, flat (% of the amount, charged once)"
        find("summary", text: "Add interest (optional)").click
        fill_in "Interest rate, flat (% of the amount, charged once)", with: "10"
        assert_selector "[data-loan-form-target=instalment]", text: "11 × $183.33, then $183.37"
        assert_selector "[data-loan-form-target=total]", text: "$2,200.00"
        assert_selector "[data-loan-form-target=rateOut]", text: "10%, about 18% a year (APR)"
        assert_selector "[data-loan-form-target=lent]", text: "$2,000.00"
        # Legal P1-1..P1-3: about 18% a year warns on a personal loan, word for word.
        assert_selector "p.rate-warn[role=note]", exact_text: RATE_WARNING.sub("{apr}", "18%")
        # A joint loan keeps the APR line with no warning.
        pick_chip "The household"
        assert_selector "[data-loan-form-target=rateOut]", text: "10%, about 18% a year (APR)"
        assert_no_selector ".rate-warn", visible: true
        pick_chip "Me, to my pocket"
        # The boundary is the APR before rounding: exactly 5.00% is quiet, 5.4% ("about 5%") warns.
        fill_in "How much?", with: "120"
        fill_in "Months to repay", with: "1"
        fill_in "Interest rate, flat (% of the amount, charged once)", with: "0.42"
        assert_selector "[data-loan-form-target=rateOut]", text: "0.42%, about 5% a year (APR)"
        assert_no_selector ".rate-warn", visible: true
        fill_in "How much?", with: "119.76"
        assert_selector "p.rate-warn", exact_text: RATE_WARNING.sub("{apr}", "5%")
        fill_in "How much?", with: "100"
        fill_in "Interest rate, flat (% of the amount, charged once)", with: "0.45"
        assert_selector "[data-loan-form-target=rateOut]", text: "0.45%, about 5% a year (APR)"
        assert_selector "p.rate-warn", exact_text: RATE_WARNING.sub("{apr}", "5%")
        fill_in "How much?", with: "2000"
        fill_in "Months to repay", with: "12"
        fill_in "Interest rate, flat (% of the amount, charged once)", with: "10"
        assert_selector "p.rate-warn", exact_text: RATE_WARNING.sub("{apr}", "18%")
        assert_select "First payment", selected: I18n.l(Loans::Schedule.earliest_start_on(@household), format: "%-d %b %Y")
        click_on "Ask to borrow"
      end
      assert_selector "h1", text: "Phone"
      assert_text "Waiting for another member to approve"
    end

    using_session(:rudo) do
      sign_in_through_ui @rudo
      within("#loan-notice") do
        assert_text "Tendai asks to borrow $2,000.00 from the piggy"
        click_on "Review the request"
      end
      assert_selector ".terms .kv", text: /Interest rate \(flat\)\s*10%, about 18% a year \(APR\)/
      assert_selector ".terms p.rate-warn[role=note]", exact_text: RATE_WARNING.sub("{apr}", "18%")
      fill_in "Note (optional)", with: "Go for it"
      click_on "Approve and pay out"
      assert_text "Approved. $2,000.00 left the piggy."
      assert_selector ".lpill", text: /open/i
    end

    # The first payment is the next month start (N22): come back the day after.
    travel_to Loans::Schedule.earliest_start_on(@household).in_time_zone(@household.zone).change(hour: 12) + 1.day

    using_session(:tendai) do
      # Live: the loan page refreshes when Rudo approves (Broadcaster refresh).
      assert_selector ".history", text: "Rudo approved"
      visit root_path
      assert_selector "#piggy_card .lent", text: "Lent out $2,200.00, coming back"
      visit pocket_path
      assert_selector ".pocket-bar"
      find(".dock a.main").click
      within "#sheet" do
        assert_selector ".split.repay .ln", text: "Repay piggy · Phone"
        assert_selector ".split.repay .need", text: "owes $183.33 · behind"
        fill_in "Sent electronically", with: "200"
        click_on "Fill to budget"
        assert_field "Repay piggy · Phone", with: "183.33"
        click_on "Rest to piggy"
        assert_text "Every note has a home"
        click_on "Stuff the envelopes"
      end
      assert_no_selector "#sheet .split"
    end

    using_session(:rudo) do
      visit loans_path
      within("section[aria-label=Open]") do
        assert_text "Paid\n$183.33"
        click_on "Phone"
      end
      assert_selector ".history", text: "Tendai repaid $183.33 — Phone, 1 of 12"
      assert_no_text "Spending"
    end
  end

  test "a joint loan's due instalment is a cash-in row that can be removed" do
    loan = back_then(@household.month_range.begin - 10.days) do # asked last month: due this month (N22)
      Loans::Request.call(household: @household, user: @rudo, kind: :joint, principal_cents: 8_000, months: 2,
        purpose: "Date night", destination_envelope_id: @groceries.id).tap { Loans::Approve.call(loan: it, user: @tendai) }
    end

    sign_in_through_ui @rudo
    find(".dock a.main").click
    within "#sheet" do
      assert_selector ".split.repay .ln", text: "Repay piggy · Date night"
      assert_selector ".split.repay .need", text: /owes \$40\.00 · (behind|due now)/
      find("button[aria-label='Not this time: Date night']").click
      assert_no_selector ".split.repay"
      fill_in "Sent electronically", with: "50"
      click_on "Fill to budget"
      click_on "Rest to piggy"
      click_on "Stuff the envelopes"
    end
    assert_no_selector "#sheet .split"
    assert_equal 0, loan.reload.paid_cents
  end
end
