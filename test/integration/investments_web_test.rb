require "test_helper"

# Investments on the web: add one, record payments with their costs, see the
# totals, undo, archive, and manage the list of costs. An investment's money
# is never cash on the table.
class InvestmentsWebTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 18, 12)
    @household = create_household(user: create_user("Kuda"), name: "Paradzayi family")
    @kuda = owner_of(@household)
    @income = env(@household, "Groceries")
    cash_in!(@household, { @income => 200_000 })
    sign_in_with_household(@kuda, @household)
  end

  teardown { travel_back }

  def add_stand!
    post investments_path, params: { investment: { name: "Stand 7001", payee: "Rawson Properties", price: "16,618",
      monthly_payment: "265", target_on: "2032-12-31", envelope_id: @income.id } }
    @household.investments.find_by!(name: "Stand 7001")
  end

  def type(name) = ChargeType.for(@household).find_by!(name: name)

  test "an empty list invites the first investment, and the Money hub leads here" do
    get investments_path
    assert_response :success
    assert_select ".empty h2", "Nothing here yet"
    assert_select "a#add-investment[href=?]", new_investment_path
    get money_path
    assert_select "a#hub-investments[href=?]", investments_path
    get root_path
    assert_select "#table-investments h2", 0
  end

  test "F1: add a stand, pay the first instalment with its two charges, and read every figure" do
    get new_investment_path
    assert_response :success
    stand = add_stand!
    assert_redirected_to investment_path(stand)

    get new_investment_payment_path(stand)
    assert_response :success
    assert_select "input#payment_amount[value=?]", "265"
    assert_select "label", "Bank charge"
    assert_select "label", "Platform fee"
    assert_select "select#payment_envelope_id option[selected]", /Groceries/

    post investment_payments_path(stand), params: { payment: { amount: "500", envelope_id: @income.id, note: "First instalment",
      charges: { type("Platform fee").id => "16.80", type("Bank charge").id => "8.75", type("VAT").id => "" } } }
    assert_redirected_to investment_path(stand)
    follow_redirect!
    assert_select ".flash", /Recorded. \$16,118.00 left on Stand 7001/
    assert_select "#inv-paid", "$500.00"
    assert_select "#inv-left", "$16,118.00"
    assert_select "#inv-costs", "$25.55"
    assert_select "#inv-paid-out", "$525.55"
    assert_select "#inv-full-cost", "$16,643.55"
    assert_select "#inv-payments li", 1
    assert_select "#inv-payments li", /\$500.00 toward it.*from Groceries.*Platform fee \$16.80 · Bank charge \$8.75.*First instalment/m
    assert_equal 200_000 - 52_555, @income.reload.balance_cents

    # The table: the cash total is the envelopes only; the stand has its own section.
    get root_path
    assert_select "#table-investments h3", "Stand 7001"
    assert_select "#table-investments .pig-bal", "$500.00"
    assert_equal 147_445, Ledger::Snapshot.new(@household).cash_in_envelopes_cents

    # Activity and the entry page tell it apart from a spend.
    entry = @household.entries.find_by!(kind: "investment")
    get entries_path
    assert_select "##{ActionView::RecordIdentifier.dom_id(entry)}", /Paid into Stand 7001/
    get entry_path(entry)
    assert_select ".entry-facts", /Investment.*Stand 7001.*Toward it.*\$500.00.*Platform fee.*\$16.80/m

    # R16: the month summary says it apart from spending.
    get month_summary_path
    assert_select "#month-invested-USD", /\$525.55 paid into investments, \$25.55 of it fees and taxes/
    assert_equal 0, Ledger::Snapshot.new(@household).spent_total_cents

    # R12: next time, the costs used last time come first.
    get new_investment_payment_path(stand)
    assert_select ".inv-costs > .inv-cost-row label", count: 2
  end

  test "R8: undoing the entry takes the payment off the investment" do
    stand = add_stand!
    post investment_payments_path(stand), params: { payment: { amount: "500", envelope_id: @income.id } }
    entry = @household.entries.find_by!(kind: "investment")
    post reverse_entry_path(entry)
    get investment_path(stand)
    assert_select "#inv-paid", "$0.00"
    assert_select "#inv-payments", 0
    assert_equal 200_000, @income.reload.balance_cents
  end

  test "a cost typed by name joins the list; a tax on its own is a payment; a backdated payment keeps its date" do
    stand = add_stand!
    post investment_payments_path(stand), params: { payment: { amount: "", envelope_id: @income.id, date: "2026-12-01",
      new_charge_name: "Transfer duty", new_charge_category: "tax", new_charge_amount: "120" } }
    assert_redirected_to investment_path(stand)
    assert_equal "tax", @household.charge_types.find_by!(name: "Transfer duty").category
    entry = @household.entries.find_by!(kind: "investment")
    assert_equal Date.new(2026, 12, 1), entry.occurred_at.in_time_zone(@household.zone).to_date
    get investment_path(stand)
    assert_select "#inv-paid", "$0.00"
    assert_select "#inv-costs", "$120.00"
    assert_select "#inv-payments li", /Costs only/
  end

  test "a refused payment re-renders the form with what was typed" do
    stand = add_stand!
    post investment_payments_path(stand), params: { payment: { amount: "", envelope_id: @income.id } }
    assert_response :unprocessable_entity
    assert_select ".err", /how much went toward it/
    post investment_payments_path(stand), params: { payment: { amount: "500", envelope_id: @income.id, date: "2027-01-01" } }
    assert_response :unprocessable_entity
    assert_select ".err", /future/
    assert_select "input#payment_amount[value=?]", "500"
    post investment_payments_path(stand), params: { payment: { amount: "abc", envelope_id: @income.id } }
    assert_response :unprocessable_entity
    assert_equal 0, @household.entries.where(kind: "investment").count
  end

  test "edit, archive and reopen; an archived investment takes no payment and leaves the table" do
    stand = add_stand!
    patch investment_path(stand), params: { investment: { name: "Stand 7001 Madokero", price: "17000" } }
    assert_redirected_to investment_path(stand)
    assert_equal [ "Stand 7001 Madokero", 1_700_000 ], stand.reload.values_at(:name, :price_cents)
    post archive_investment_path(stand)
    assert_redirected_to investments_path
    follow_redirect!
    assert_select "details.inv-archived", /Stand 7001 Madokero/
    post investment_payments_path(stand), params: { payment: { amount: "5", envelope_id: @income.id } }
    assert_response :unprocessable_entity
    get root_path
    assert_select "#table-investments h3", 0
    post reopen_investment_path(stand)
    assert stand.reload.active?
  end

  test "an invalid investment re-renders the form" do
    post investments_path, params: { investment: { name: "", price: "x" } }
    assert_response :unprocessable_entity
    assert_select ".err", /Name can't be blank/
  end

  test "R11: add, rename, archive and bring back a cost" do
    get charge_types_path
    assert_response :success
    assert_select "#cost-types li", 8
    post charge_types_path, params: { charge_type: { name: "IMTT", category: "tax" } }
    assert_redirected_to charge_types_path
    imtt = @household.charge_types.find_by!(name: "IMTT")
    post charge_types_path, params: { charge_type: { name: "imtt", category: "fee" } }
    assert_response :unprocessable_entity
    assert_select ".err", /already on the list/
    patch charge_type_path(imtt), params: { charge_type: { name: "IMTT 2%", category: "tax" } }
    assert_equal "IMTT 2%", imtt.reload.name
    delete charge_type_path(imtt)
    assert imtt.reload.archived?
    stand = add_stand!
    get new_investment_payment_path(stand)
    assert_select "label", { text: "IMTT 2%", count: 0 }
    patch charge_type_path(imtt, restore: 1)
    assert_not imtt.reload.archived?
  end

  test "another household's investment and cost are a 404" do
    other = create_household(name: "Moyo family")
    theirs = other.investments.create!(name: "Their car", created_by: owner_of(other))
    get investment_path(theirs)
    assert_response :not_found
    post investment_payments_path(theirs), params: { payment: { amount: "5", envelope_id: @income.id } }
    assert_response :not_found
    patch charge_type_path(ChargeType.for(other).first), params: { charge_type: { name: "Mine now" } }
    assert_response :not_found
  end
end
