require "test_helper"

# Loans and the rest of Dura: account closure (N12, N18) and the coach (N17).
class LoansClosureAndCoachTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 10, 28, 12)
    @household = create_household(name: "Moyo family")
    @rudo = owner_of(@household)
    @tendai = create_user("Tendai")
    @household.memberships.create!(user: @tendai, role: "member")
    @piggy = @household.piggy
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @piggy => 250_000, @groceries => 20_000 })
  end

  teardown { travel_back }

  def request!(user, kind: :personal, principal: 10_000, purpose: "Phone", **opts)
    Loans::Request.call(household: @household, user: user, kind: kind, principal_cents: principal, months: 4,
      rate_bps: 1_000, purpose: purpose, **opts)
  end

  test "N18: every user FK on the loan tables is re-pointed by Users::Closure" do
    columns = %w[loans loan_events loan_instalments].flat_map do |table|
      ActiveRecord::Base.connection.foreign_keys(table).select { it.to_table == "users" }.map { [ table.classify, it.column.to_sym ] }
    end
    assert_equal 4, columns.size
    columns.each { |model, column| assert_includes Users::Closure::REFERENCES, [ model, column ] }
  end

  test "N12/N18: closing a borrower keeps the household's books balanced and its loans intact under the stand-in" do
    personal = request!(@tendai)
    Loans::Approve.call(loan: personal, user: @rudo, note: "Go ahead")
    Loans::Repay.call(loan: personal, user: @tendai, amount_cents: 2_750)
    joint = request!(@rudo, kind: :joint, destination_envelope_id: @groceries.id)
    Loans::Approve.call(loan: joint, user: @tendai)
    pending = request!(@tendai, purpose: "Bicycle")
    piggy_before = @piggy.reload.balance_cents
    pocket = @tendai.reload.pocket

    Users::Closure.request!(@tendai)
    travel Users::Closure::CLOSE_AFTER + 1.hour do
      assert_equal 1, CloseAccountsJob.perform_now
    end

    assert_not User.exists?(@tendai.id)
    assert_not Household.exists?(pocket.id)
    stand_in = personal.reload.borrower
    assert stand_in.former_member?
    assert_equal @household.id, stand_in.former_member_of_id
    assert_equal "Tendai", stand_in.display_name
    assert_equal stand_in, personal.requested_by
    assert_equal stand_in, joint.reload.decided_by
    assert personal.open?
    assert_nil personal.pocket_id, "the pocket went with the account"
    assert_equal 11_000 - 2_750, personal.remaining_cents
    assert_equal 2_750, personal.paid_cents, "the household still counts the repayment"
    assert_nil personal.events.find_by!(kind: "repaid").pocket_entry_id
    assert_equal "cancelled", pending.reload.status
    assert_equal [ stand_in ], LoanEvent.where(household: @household).where.not(actor: @rudo).map(&:actor).uniq
    assert_equal piggy_before, @piggy.reload.balance_cents
    assert_ledger_consistent(@household)
    assert_empty LedgerVerifyJob.perform_now

    error = assert_raises(Ledger::Error) { Loans::Repay.call(loan: personal, user: @rudo, amount_cents: 100) }
    assert_equal "Tendai has closed their account. Another member can forgive what's left.", error.message
    Loans::Forgive.call(loan: personal, user: @rudo, amount_cents: personal.remaining_cents)
    assert personal.reload.closed?
  end

  test "N17: the coach is never given loan records; pocket entries never reach it" do
    secret = request!(@tendai, purpose: "Secret bicycle")
    personal = request!(@tendai, purpose: "Phone")
    Loans::Approve.call(loan: personal, user: @rudo, note: "Private approval note")
    Loans::Repay.call(loan: personal, user: @tendai, amount_cents: 2_750, note: "Private repayment note")
    pocket = @tendai.reload.pocket
    Ledger::RecordSpend.call(household: pocket, user: @tendai, budget_envelope_id: env(pocket, "Spending").id,
      cash_envelope_id: env(pocket, "Spending").id, amount_cents: 1_234, note: "Pocket-only shoes")

    [ Coach::Context.new(@household).to_json, Coach::Context.new(@household, visible_user_ids: [ @rudo.id ]).to_json ].each do |json|
      assert_no_match(/loan_events|instalment|schedule|interest|rate_bps|"loans"/i, json)
      assert_not_includes json, secret.purpose, "a request is a loan record, not an entry"
      assert_not_includes json, "Private approval note"
      assert_not_includes json, "Private repayment note"
      assert_not_includes json, "Pocket-only shoes"
      assert_not_includes json, "Spending"
    end
    assert_not Coach::Context.new(@household).to_h.key?(:loans)
  end
end
