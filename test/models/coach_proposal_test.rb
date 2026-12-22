require "test_helper"

# PRD §8.7: changes the coach drafts are typed, validated against the
# household, applied once on confirm through the normal services, and expire.
class CoachProposalTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
    @piggy = @household.piggy
    cash_in!(@household, { @groceries => 5_000, @transport => 3_000 })
    @other = create_household(name: "Theirs")
  end

  def draft(*lines, household: @household, user: @user)
    message = CoachMessage.create!(household: household, user: user, role: "assistant", content: "Here you go.")
    CoachProposal.create!(household: household, user: user, coach_message: message, lines: lines)
  end

  def line(type, **attrs) = { "type" => type }.merge(attrs.stringify_keys)

  def from_tool(type, **args)
    Coach::Proposals.find(type).from_tool(args, household: @household, user: @user)
  end

  # ---- spend ----

  test "spend: drafted from the model's words and recorded on confirm" do
    change = from_tool("spend", envelope: "groceries", amount: 12, note: "Bread")
    assert change.valid?, change.errors.full_messages.to_sentence
    assert_equal @groceries.id, change.budget_envelope_id
    assert_equal 1_200, change.amount_cents
    assert_match "Record a $12.00 spend from", change.summary
    assert_match "$50.00 → $38.00", change.detail

    proposal = draft(change.to_payload)
    assert_difference -> { @household.entries.where(kind: "spend").count }, 1 do
      proposal.confirm!
    end
    assert proposal.confirmed?
    assert_equal 3_800, @groceries.reload.balance_cents
    entry = @household.entries.find(proposal.results.first["entry_id"])
    assert_equal @user, entry.created_by
    assert_equal "Bread", entry.note
    assert_ledger_consistent(@household)
  end

  test "spend: paid from another envelope makes an IOU, like the form" do
    change = from_tool("spend", envelope: "Groceries", amount: 5, paid_from: "Transport")
    draft(change.to_payload).confirm!
    assert_equal 2_500, @transport.reload.balance_cents
    assert_equal 5_000, @groceries.reload.balance_cents
    assert_equal 1, Ious::Calculator.new(@household).call.size
  end

  test "spend: invalid amounts, unknown envelopes, the piggy and future dates are refused" do
    assert_not from_tool("spend", envelope: "Groceries", amount: 0).valid?
    assert_not from_tool("spend", envelope: "Groceries", amount: -4).valid?
    assert_not from_tool("spend", envelope: "Groceries", amount: 12, date: (@household.today + 1).iso8601).valid?
    assert_match "no spending envelope", from_tool("spend", envelope: "Piggy bank", amount: 1)
    assert_match "no spending envelope", from_tool("spend", envelope: "Holidays", amount: 1)
    assert_match "YYYY-MM-DD", from_tool("spend", envelope: "Groceries", amount: 1, date: "yesterday")
  end

  test "an ambiguous partial name asks which one instead of guessing" do
    @household.envelopes.create!(name: "Gas bottle", color: Envelope::COLORS.first)
    assert_match "could be", from_tool("spend", envelope: "ga", amount: 1)
  end

  # ---- move ----

  test "move: feeds the piggy by its nickname" do
    change = from_tool("move", from: "Transport", to: "the piggy", amount: 20)
    assert change.valid?
    assert_match "Feed the piggy $20.00", change.summary
    proposal = draft(change.to_payload)
    proposal.confirm!
    assert proposal.confirmed?, proposal.error
    assert_equal 2_000, @piggy.reload.balance_cents
    assert_equal 1_000, @transport.reload.balance_cents
  end

  test "move: same envelope twice is refused" do
    assert_not from_tool("move", from: "Groceries", to: "Groceries", amount: 1).valid?
  end

  # ---- bill ----

  test "new bill: added like the Bills form, with its due dates" do
    due = @household.today + 10
    change = from_tool("new_bill", name: "Internet", amount: 45, envelope: "Airtime & data", due_on: due.iso8601)
    assert change.valid?, change.errors.full_messages.to_sentence
    assert_equal "monthly", change.repeat
    proposal = draft(change.to_payload)
    assert_difference -> { @household.bills.count }, 1 do
      proposal.confirm!
    end
    bill = @household.bills.last
    assert_equal [ "Internet", 4_500, due, @user ], [ bill.name, bill.amount_cents, bill.due_on, bill.created_by ]
    assert bill.occurrences.any?, "occurrences: #{BillOccurrence.where(bill_id: bill.id).count} #{@household.month_range.inspect}"
    assert_equal 0, @household.entries.where(kind: "spend").count, "a bill moves no money"
  end

  test "new bill: a bad repeat or a missing name is refused" do
    assert_not from_tool("new_bill", name: "Rent", amount: 300, envelope: "Groceries", due_on: @household.today.iso8601, repeat: "daily").valid?
    assert_not from_tool("new_bill", name: "", amount: 300, envelope: "Groceries", due_on: @household.today.iso8601).valid?
  end

  # ---- goal and budget ----

  test "set goal: through Goals::Set, on the named envelope" do
    change = from_tool("set_goal", envelope: "Transport", target: 300, goal_name: "School fees", due_on: (@household.today + 90).iso8601)
    assert change.valid?
    proposal = draft(change.to_payload)
    proposal.confirm!
    assert proposal.confirmed?, proposal.error
    @transport.reload
    assert_equal [ 30_000, "School fees", @household.today + 90 ], [ @transport.goal_cents, @transport.goal_name, @transport.goal_due_on ]
  end

  test "set goal: a past date or zero target is refused" do
    assert_not from_tool("set_goal", envelope: "Transport", target: 300, due_on: (@household.today - 1).iso8601).valid?
    assert_not from_tool("set_goal", envelope: "Transport", target: 0).valid?
  end

  test "set budget: changes the monthly budget, zero removes it" do
    draft(from_tool("set_budget", envelope: "Groceries", amount: 250).to_payload).confirm!
    assert_equal 25_000, @groceries.reload.monthly_budget_cents
    change = from_tool("set_budget", envelope: "Groceries", amount: 0)
    assert change.valid?
    assert_match "Remove", change.summary
    assert_not from_tool("set_budget", envelope: "Groceries", amount: -1).valid?
  end

  # ---- reminders ----

  test "reminder timing: the asker's own setting, switched on" do
    @user.update!(bill_reminder_opted_out_at: Time.current)
    change = from_tool("reminder_timing", days_before: 2)
    assert change.valid?
    draft(change.to_payload).confirm!
    @user.reload
    assert_equal 2, @user.bill_reminder_days_before
    assert @user.bill_reminders_subscribed?
    assert_not from_tool("reminder_timing", days_before: 30).valid?
  end

  test "notification settings: the asker's own, checked like the API, and never security" do
    change = from_tool("notification_setting", change: "push", category: "shopping", on: false)
    assert change.valid?
    assert_equal "Stop sending shopping lists to your phone", change.summary
    draft(change.to_payload).confirm!
    assert_not NotificationPreference.for(@user.reload, "shopping").push

    draft(from_tool("notification_setting", change: "spends_over", amount: "20").to_payload).confirm!
    assert_equal 2_000, NotificationPreference.for(@user.reload, "money").options["spends_over_cents"]

    quiet = from_tool("notification_setting", change: "quiet_hours", from: "22:00", to: "06:00")
    assert_equal "Keep your phone quiet from 22:00 to 06:00", quiet.summary
    draft(quiet.to_payload).confirm!
    assert_equal [ true, "22:00", "06:00" ], @user.reload.values_at(:quiet_hours_enabled, :quiet_hours_start, :quiet_hours_end)

    draft(from_tool("notification_setting", change: "level", level: "needs_me").to_payload).confirm!
    assert_equal "needs_me", @household.memberships.find_by!(user: @user).notifications_level

    assert_not from_tool("notification_setting", change: "push", category: "security", on: false).valid?
    assert_not from_tool("notification_setting", change: "quiet_hours", from: "9pm", to: "6am").valid?
    assert_not from_tool("notification_setting", change: "level", level: "loud").valid?
    assert_not from_tool("notification_setting", change: "everything").valid?
  end

  # ---- tenancy, idempotency, expiry, all-or-nothing ----

  test "another household's envelope id never validates, at draft or confirm" do
    theirs = env(@other, "Groceries")
    assert_raises(ActiveRecord::RecordInvalid) do
      draft(line("spend", budget_envelope_id: theirs.id, cash_envelope_id: theirs.id, amount_cents: 100))
    end

    # A row tampered with after it was drafted is checked again on confirm.
    proposal = draft(line("move", from_id: @groceries.id, to_id: @transport.id, amount_cents: 100))
    proposal.update!(lines: [ line("move", from_id: env(@other, "Transport").id, to_id: @transport.id, amount_cents: 100) ])
    proposal.reload.confirm!
    assert_equal "failed", proposal.status
    assert_match "isn't one of this household's", proposal.error
    assert_equal 5_000, @groceries.reload.balance_cents
    assert_equal 0, @other.entries.where(kind: "move").count
  end

  test "a proposal belongs to a member of its household" do
    stranger = owner_of(@other)
    assert_raises(ActiveRecord::RecordInvalid) do
      draft(line("set_budget", envelope_id: @groceries.id, monthly_budget_cents: 100), user: stranger)
    end
  end

  test "confirming twice applies once" do
    proposal = draft(line("spend", budget_envelope_id: @groceries.id, cash_envelope_id: @groceries.id, amount_cents: 700))
    assert_difference -> { @household.entries.count }, 1 do
      proposal.confirm!
      CoachProposal.find(proposal.id).confirm!
      proposal.confirm!
    end
    assert_equal 4_300, @groceries.reload.balance_cents
  end

  test "an expired card does nothing and says so" do
    proposal = draft(line("spend", budget_envelope_id: @groceries.id, cash_envelope_id: @groceries.id, amount_cents: 700))
    travel Coach::Proposals::TTL + 1.minute do
      assert proposal.expired?
      assert_no_difference -> { @household.entries.count } do
        proposal.confirm!
      end
    end
    assert_equal "expired", proposal.reload.status
  end

  test "dismissed cards can't be confirmed later" do
    before = @groceries.monthly_budget_cents
    proposal = draft(line("set_budget", envelope_id: @groceries.id, monthly_budget_cents: 9_900))
    proposal.dismiss!
    proposal.confirm!
    assert_equal "dismissed", proposal.reload.status
    assert_equal before, @groceries.reload.monthly_budget_cents
  end

  test "several lines are all-or-nothing, and the service's message lands on the card" do
    proposal = draft(
      line("spend", budget_envelope_id: @groceries.id, cash_envelope_id: @groceries.id, amount_cents: 700),
      line("move", from_id: @transport.id, to_id: @piggy.id, amount_cents: 500)
    )
    @piggy.update!(archived_at: Time.current) # changes between draft and confirm
    assert_no_difference -> { @household.entries.count } do
      proposal.confirm!
    end
    assert_equal "failed", proposal.status
    assert proposal.error.present?
    assert_equal 5_000, @groceries.reload.balance_cents

    ok = draft(
      line("spend", budget_envelope_id: @transport.id, cash_envelope_id: @transport.id, amount_cents: 100),
      line("set_budget", envelope_id: @transport.id, monthly_budget_cents: 4_000)
    )
    ok.confirm!
    assert ok.confirmed?, ok.error
    assert_equal 2, ok.results.size
  end

  test "a service failure inside the transaction rolls back the earlier lines" do
    proposal = draft(
      line("spend", budget_envelope_id: @groceries.id, cash_envelope_id: @groceries.id, amount_cents: 700),
      line("set_goal", envelope_id: @transport.id, target_cents: 1_000)
    )
    # Valid when checked, refused by the service itself.
    Goals::Set.define_method(:call_original, Goals::Set.instance_method(:call))
    Goals::Set.define_method(:call) { envelope.tap { it.errors.add(:base, "Goal refused") } }
    proposal.confirm!
    assert_equal "failed", proposal.status
    assert_equal "Goal refused", proposal.error
    assert_equal 5_000, @groceries.reload.balance_cents
  ensure
    if Goals::Set.method_defined?(:call_original)
      Goals::Set.define_method(:call, Goals::Set.instance_method(:call_original))
      Goals::Set.remove_method(:call_original)
    end
  end

  test "an unknown type never confirms" do
    message = CoachMessage.create!(household: @household, user: @user, role: "assistant", content: "x")
    assert_raises(ActiveRecord::RecordInvalid) do
      CoachProposal.create!(household: @household, user: @user, coach_message: message, lines: [ { "type" => "wire_money", "amount_cents" => 1 } ])
    end
  end

  test "the payload is encrypted at rest" do
    proposal = draft(line("spend", budget_envelope_id: @groceries.id, cash_envelope_id: @groceries.id, amount_cents: 700, note: "Secret bread"))
    raw = CoachProposal.connection.select_value("SELECT lines FROM coach_proposals WHERE id = #{proposal.id}")
    assert_not_includes raw, "Secret bread"
    assert_equal "Secret bread", proposal.reload.changes.first.note
  end

  test "every registered type declares a tool, and the propose tools draft into the turn only" do
    Coach::Proposals.types.each do |type|
      assert type.tool_description.present?, "#{type} has no tool description"
      assert type.tool_params.any?, "#{type} has no tool params"
    end

    turn = Coach::Turn.new(@household, @user)
    tools = Coach::Tools.for(@household, user: @user, turn: turn).index_by(&:name)
    assert_equal Coach::Proposals.types.map(&:tool_name).sort, tools.keys.grep(/\Apropose_/).sort
    result = tools["propose_spend"].call(envelope: "Groceries", amount: 3)
    assert result[:drafted]
    tools["propose_spend"].call(envelope: "Groceries", amount: 3) # a repeated call doesn't double it
    assert_equal 1, turn.lines.size
    assert tools["propose_spend"].call(envelope: "Nope", amount: 3)[:error]
    assert_equal 5_000, @groceries.reload.balance_cents, "drafting writes nothing"

    background = Coach::Tools.for(@household).map(&:name)
    assert_empty background.grep(/\Apropose_|\Ashow\z/), "background work can't draft or show"
  end
end
