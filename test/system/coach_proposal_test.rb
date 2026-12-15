require "application_system_test_case"
require_relative "../test_helpers/fake_coach_llm"

# PRD §8.7 in a real browser, with the model stubbed: ask -> a card that
# needs an OK appears -> Confirm -> the ledger changed.
class CoachProposalSystemTest < ApplicationSystemTestCase
  include LedgerTestHelper
  include FakeCoachLlm

  test "ask the coach to record a spend, confirm the card, and the money moves" do
    household = create_household
    user = give_ai_consent!(owner_of(household))
    groceries = env(household, "Groceries")
    cash_in!(household, { groceries => 5_000 })

    script = lambda do |tools, _question|
      ref = tools["spending_by_envelope"].call[:ref]
      tools["show"].call(component: "bar_chart", source: ref)
      tools["propose_spend"].call(envelope: "Groceries", amount: 12, note: "Bread")
      "Here is the spend. Check it and tap Confirm."
    end

    with_fake_llm(script) do
      sign_in_through_ui(user)
      visit coach_path
      find("input[name='message[content]']").set("I spent 12 on bread from groceries")
      click_on "Ask"

      within ".coach-card.proposal" do
        assert_selector ".pill", text: /needs your ok/i
        assert_text "Record a $12.00 spend from"
        assert_selector "button", text: "Not now"
        click_on "Confirm"
        assert_selector ".pill", text: /done/i
        assert_text "Recorded $12.00 from Groceries: Bread."
        assert_selector "button", text: "Undo"
      end
      assert_selector ".ui-bars .ui-bar", minimum: 1
    end

    assert_equal 3_800, groceries.reload.balance_cents
    assert_equal "Bread", household.entries.where(kind: "spend").sole.note
  end
end
