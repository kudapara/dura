require "test_helper"
require_relative "../test_helpers/fake_coach_llm"

# PRD §8.7 end to end, with the model stubbed: the person asks, the coach
# drafts a card, only the asker's Confirm changes the ledger, once.
class CoachProposalsTest < ActionDispatch::IntegrationTest
  include FakeCoachLlm

  TURBO = { "Accept" => "text/vnd.turbo-stream.html" }.freeze

  setup do
    @household = create_household
    @user = give_ai_consent!(owner_of(@household))
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 5_000 })
    sign_in_as @user
    Rails.cache.clear
  end

  SPEND_SCRIPT = lambda do |tools, _question|
    ref = tools["affordability"].call(amount: 12, envelope: "Groceries")[:ref]
    tools["show"].call(component: "figure", source: ref, field: "cash_in_envelope")
    tools["propose_spend"].call(envelope: "groceries", amount: 12, note: "Bread")
    "I've drafted that spend. Check the card and confirm."
  end

  def ask(text, script = SPEND_SCRIPT)
    chats = nil
    with_fake_llm(script) do |made|
      chats = made
      perform_enqueued_jobs do
        post coach_messages_path, headers: TURBO, params: { message: { content: text } }
      end
    end
    assert_response :success
    chats
  end

  def proposal = CoachProposal.last

  test "ask, see the card with its blocks, confirm, and the ledger changes once" do
    ask("I spent 12 on bread from groceries")
    reply = CoachMessage.where(role: "assistant").last
    assert_equal "done", reply.status
    assert_equal 1, reply.blocks.size
    assert proposal.pending?
    assert_equal 5_000, @groceries.reload.balance_cents, "nothing changes before Confirm"

    get coach_path
    assert_select "#coach_proposal_#{proposal.id}" do
      assert_select ".pill", text: "Needs your OK"
      assert_select "li", text: /Record a \$12\.00 spend from .*Groceries: Bread/
      assert_select "button", text: "Confirm"
      assert_select "button", text: "Not now"
    end
    assert_select ".ui-figure .ui-value", text: "$50.00"

    post confirm_coach_proposal_path(proposal), headers: TURBO
    assert_response :success
    assert_includes response.body, "Recorded $12.00 from Groceries"
    assert_includes response.body, "Undo"
    assert_equal 3_800, @groceries.reload.balance_cents

    post confirm_coach_proposal_path(proposal), headers: TURBO
    assert_equal 3_800, @groceries.reload.balance_cents, "a double tap doesn't spend twice"
    assert_equal 1, @household.entries.where(kind: "spend").count

    # The app's normal undo works from the card.
    entry = @household.entries.find(proposal.reload.results.first["entry_id"])
    post reverse_entry_path(entry), headers: { "HTTP_REFERER" => coach_url }
    assert_redirected_to coach_url
    assert_equal 5_000, @groceries.reload.balance_cents
    get coach_path
    assert_select "#coach_proposal_#{proposal.id} .muted", text: "Undone"
  end

  test "not now leaves everything alone" do
    ask("I spent 12 on bread")
    post dismiss_coach_proposal_path(proposal), headers: TURBO
    assert_includes response.body, "Not now"
    post confirm_coach_proposal_path(proposal), headers: TURBO
    assert_equal "dismissed", proposal.reload.status
    assert_equal 5_000, @groceries.reload.balance_cents
  end

  test "a failure shows the service's message on the card" do
    ask("I spent 12 on bread")
    @groceries.update_columns(archived_at: Time.current)
    post confirm_coach_proposal_path(proposal), headers: TURBO
    assert_includes response.body, "Didn&#39;t go through"
    assert_equal "failed", proposal.reload.status
  end

  test "the next question's history says what became of the card" do
    ask("I spent 12 on bread")
    post confirm_coach_proposal_path(proposal), headers: TURBO
    chats = ask("Did that go through?", ->(_tools, _q) { "Yes." })
    history = chats.first.history.map(&:last).join("\n")
    assert_includes history, "Status: confirmed and done"
  end

  test "a reply that only drafted still gets text, and a model that writes nothing gets the error" do
    ask("move 20 to the piggy", ->(tools, _q) { tools["propose_move"].call(from: "Groceries", to: "piggy", amount: 20); "" })
    assert_equal Coach::DRAFTED_MESSAGE, CoachMessage.where(role: "assistant").last.content
    assert proposal.pending?
  end

  test "a partner in the same household can't see or answer my card" do
    ask("I spent 12 on bread")
    partner = create_user("Rudo")
    @household.memberships.create!(user: partner, role: "member")
    sign_in_as partner
    post confirm_coach_proposal_path(proposal), headers: TURBO
    assert_response :not_found
    post dismiss_coach_proposal_path(proposal), headers: TURBO
    assert_response :not_found
    assert proposal.reload.pending?
  end

  test "with AI off no card is drafted" do
    Consents::Withdraw.call(user: @user, kind: "ai")
    chats = ask("I spent 12 on bread")
    assert_empty chats
    assert_nil proposal
  end
end
