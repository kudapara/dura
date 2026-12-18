require "test_helper"

class HouseholdsServicesTest < ActiveSupport::TestCase
  test "the demo household is flagged, consistent and has activity" do
    user = create_user
    demo = Households::DemoBuilder.call(user: user)

    assert demo.demo?
    assert demo.entries.count >= 10
    assert_ledger_consistent demo
    assert Ious::Calculator.new(demo).call.any?, "demo shows an IOU"
  end

  test "demo households can't be joined by code" do
    demo = Households::DemoBuilder.call(user: create_user)
    code = demo.regenerate_join_code!
    assert_nil Household.real.find_by_active_join_code(code)
  end

  test "export includes every live and undone entry with postings" do
    household = create_household
    groceries = env(household, "Groceries")
    entry = cash_in!(household, { groceries => 1_000 })
    Ledger::Reverse.call(household: household, user: owner_of(household), entry_id: entry.id)

    data = JSON.parse(Households::Export.new(household).to_json)
    assert_equal 2, data["entries"].size
    csv = CSV.parse(Households::Export.new(household).to_csv, headers: true)
    assert_equal 0, csv.sum { Money.parse(it["amount"]) }
  end

  test "export counts each entry's receipt files" do
    household = create_household
    groceries = env(household, "Groceries")
    cash_in!(household, { groceries => 1_000 })
    png = -> { { io: file_fixture("receipt.png").open, filename: "r.png", content_type: "image/png", identify: false } }
    entry = spend!(household, groceries, 100, receipts: [ png.call, png.call ])

    data = JSON.parse(Households::Export.new(household).to_json)
    assert_equal 2, data["entries"].find { it["id"] == entry.id }["receipt_files"]
    assert(data["entries"].reject { it["id"] == entry.id }.none? { it.key?("receipt_files") })
  end

  test "export carries debts, their history and the planner's choices" do
    household = create_household
    user = owner_of(household)
    debt = Debts::Add.call(household: household, user: user,
      attributes: { name: "Visa", kind: "credit_card", balance: "300", rate: "18.5", minimum_payment: "50" })
    Debts::Pay.call(debt: debt, user: user, amount_cents: 5_000, note: "December")
    Debts::SavePreferences.call(household: household, strategy: "smallest_balance", extra_cents: 2_500)

    data = JSON.parse(Households::Export.new(household).to_json)
    json = data["debts"].sole
    assert_equal [ "Visa", 25_000, 1_850, 5_000 ],
      json.values_at("name", "balance_cents", "rate_bps", "minimum_payment_cents")
    assert_equal user.display_name, json["created_by"]
    assert_equal %w[added payment], json["history"].map { it["kind"] }
    assert_equal [ 5_000, 25_000 ], json["history"].last.values_at("amount_cents", "balance_after_cents")
    assert_equal({ "strategy" => "smallest_balance", "extra_cents" => 2_500 }, data["debt_plan"])

    rows = CSV.parse(Households::Export.new(household).to_csv)
    header = rows.index(Households::Export::DEBT_CSV_HEADER)
    assert header, "the debts section has its own header"
    assert_equal [ "Visa", "credit_card", "250.00", "18.50", "50.00", "active" ],
      rows[header + 1].values_at(1, 2, 5, 6, 7, 4)
  end

  test "export carries investments, each payment's lines and the cost list" do
    household = create_household
    user = owner_of(household)
    groceries = env(household, "Groceries")
    cash_in!(household, { groceries => 100_000 })
    stand = household.investments.create!(name: "Stand 7001", payee: "Rawson", price: "16618", created_by: user)
    bank = ChargeType.for(household).find_by!(name: "Bank charge")
    entry = Investments::Pay.call(investment: stand, user: user, envelope_id: groceries.id, principal_cents: 50_000,
      charges: [ { charge_type_id: bank.id, amount_cents: 875 } ])

    data = JSON.parse(Households::Export.new(household).to_json)
    assert_equal [ "Stand 7001", 1_661_800, 50_000, 875, 50_875 ],
      data["investments"].sole.values_at("name", "price_cents", "paid_cents", "charges_cents", "paid_out_cents")
    assert_equal 8, data["charge_types"].size
    json = data["entries"].find { it["id"] == entry.id }["investment"]
    assert_equal [ stand.id, 50_000, 875, [ { "name" => "Bank charge", "category" => "fee", "amount_cents" => 875 } ] ],
      json.values_at("investment_id", "principal_cents", "charges_cents", "charges")

    rows = CSV.parse(Households::Export.new(household).to_csv)
    header = rows.index(Households::Export::INVESTMENT_CSV_HEADER)
    assert_equal [ "Stand 7001", "16618.00", "500.00", "8.75", "508.75" ], rows[header + 1].values_at(1, 5, 7, 8, 9)
    lines = rows.index(Households::Export::INVESTMENT_PAYMENT_CSV_HEADER)
    assert_equal [ [ "toward it", "principal", "500.00" ], [ "Bank charge", "fee", "8.75" ] ], rows[lines + 1, 2].map { it.values_at(4, 5, 6) }
    assert_includes rows, [ entry.id.to_s, entry.occurred_at.in_time_zone(household.zone).iso8601, "investment",
      user.display_name, nil, nil, nil, "external:investments", "500.00" ]
  end

  test "export carries a forgiveness, and its undo" do
    household = create_household
    groceries, transport = env(household, "Groceries"), env(household, "Transport")
    cash_in!(household, { transport => 1_000 })
    spend!(household, groceries, 500, cash: transport)
    entry = Ledger::WriteOff.call(household: household, user: owner_of(household), debtor_id: groceries.id,
      creditor_id: transport.id)

    csv = CSV.parse(Households::Export.new(household).to_csv, headers: true)
    row = csv.find { it["entry_id"] == entry.id.to_s }
    assert_equal "write_off", row["kind"]
    assert_equal "forgiven:Groceries -> Transport", row["account"]
    assert_equal "5.00", row["amount"]

    data = JSON.parse(Households::Export.new(household).to_json)
    json = data["entries"].find { it["id"] == entry.id }
    assert_equal 500, json["write_off"]["amount_cents"]
    assert_equal groceries.id, json["write_off"]["debtor_envelope_id"]

    Ledger::Reverse.call(household: household, user: owner_of(household), entry_id: entry.id)
    undo = CSV.parse(Households::Export.new(household).to_csv, headers: true).find { it["kind"] == "write_off" && it["reversal_of"].present? }
    assert_equal "-5.00", undo["amount"]
  end

  test "export carries shopping lists and their items" do
    household = create_household(user: create_user("Rudo"))
    rudo = owner_of(household)
    groceries = env(household, "Groceries")
    list = household.grocery_lists.create!(name: "Groceries", envelope: groceries, created_by: rudo)
    item = Groceries::AddItem.call(list: list, user: rudo, name: "Bread", estimate: "1.20")
    Groceries::Tick.call(item: item, user: rudo)

    data = JSON.parse(Households::Export.new(household).to_json)
    exported = data["grocery_lists"].sole
    assert_equal [ "Groceries", groceries.id ], exported.values_at("name", "envelope_id")
    row = exported["items"].sole
    assert_equal [ "Bread", 120, "member", "Rudo", "Rudo" ],
      row.values_at("name", "estimate_cents", "estimate_source", "added_by", "ticked_by")

    section = Households::Export.new(household).to_csv.split("\n\n").find { it.start_with?("list_id,") }
    csv = CSV.parse(section, headers: true)
    assert_equal [ "Groceries", "Bread", "120" ], csv.first.values_at("list_name", "item_name", "estimate_cents")
  end
end
