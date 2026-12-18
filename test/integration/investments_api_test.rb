require "test_helper"

# Investments over the API: the same model and service as the web,
# Idempotency-Key on writes, tenancy as 404s, money as cents plus display.
class InvestmentsApiTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 18, 12)
    @household = create_household(user: create_user("Kuda"), name: "Paradzayi family")
    @kuda = owner_of(@household)
    @income = env(@household, "Groceries")
    cash_in!(@household, { @income => 200_000 })
    @token = Session.issue_token!(user: @kuda, name: "Kuda agent").token
  end

  teardown { travel_back }

  def api(method, path, params: nil, headers: {})
    send(method, "/api/v1#{path}", params: params, headers: headers.merge("Authorization" => "Bearer #{@token}"), as: params && :json)
    response.parsed_body
  end

  def hh(household = @household) = "/households/#{household.id}"

  def add!(**params)
    api(:post, "#{hh}/investments", params: { name: "Stand 7001", payee: "Rawson Properties", price: "16618",
      monthly_payment: "265", target_on: "2032-12-31", envelope_id: @income.id }.merge(params))
  end

  test "add a stand, pay with charges, replay, read it, undo, edit, archive and reopen" do
    body = add!
    assert_response :created, body.inspect
    stand = body["data"]
    assert_equal [ "Stand 7001", "Rawson Properties", true, 1_661_800, "$16,618.00", 0, 1_661_800, 26_500, "2032-12-31", @income.id ],
      stand.values_at("name", "payee", "priced", "price_cents", "price", "paid_cents", "remaining_cents", "monthly_payment_cents", "target_on", "envelope_id")

    types = api(:get, "#{hh}/charge_types")["data"]
    assert_equal ChargeType::DEFAULTS.map(&:first), types.map { it["name"] }
    platform = types.find { it["name"] == "Platform fee" }["charge_type_id"]

    payment = { amount: "500", envelope_id: @income.id, note: "First instalment", occurred_at: "2026-12-18",
      charges: [ { charge_type_id: platform, amount: "16.80" }, { name: "bank charge", amount_cents: 875 } ] }
    paid = api(:post, "#{hh}/investments/#{stand["id"]}/pay", params: payment, headers: { "Idempotency-Key" => "inst-1" })
    assert_response :created, paid.inspect
    entry = paid.dig("data", "entry")
    assert_equal "investment", entry["kind"]
    assert_equal "Paid $525.55 into Stand 7001 from Groceries ($500.00 toward it, $25.55 costs)", entry["summary"]
    assert_equal [ stand["id"], 50_000, 2_555, 52_555, @income.id ],
      entry["investment"].values_at("investment_id", "amount_cents", "charges_cents", "total_cents", "paid_from_envelope_id")
    assert_equal [ [ "Bank charge", 875 ], [ "Platform fee", 1_680 ] ], entry["investment"]["charge_lines"].map { it.values_at("name", "amount_cents") }.sort
    assert_equal 147_445, paid.dig("data", "envelopes").sole["balance_cents"]
    after = paid.dig("data", "investment")
    assert_equal [ 50_000, 1_611_800, 2_555, 52_555, 1_664_355, 3, 50_000, true ],
      after.values_at("paid_cents", "remaining_cents", "charges_cents", "paid_out_cents", "full_cost_cents", "percent", "this_month_cents", "on_track")
    assert_equal [ { "category" => "fee", "amount_cents" => 2_555, "amount" => "$25.55" } ], after["charges_by_category"]
    assert_equal [ "Kuda", 52_555 ], after["by_member"].sole.values_at("first_name", "amount_cents")
    assert_equal [ entry["id"], "2026-12-18", "First instalment" ], after["payments"].sole.values_at("entry_id", "on", "note")

    api(:post, "#{hh}/investments/#{stand["id"]}/pay", params: payment, headers: { "Idempotency-Key" => "inst-1" })
    assert_equal 1, @household.entries.where(kind: "investment").count, "the replay records nothing new"

    listed = api(:get, "#{hh}/investments")
    assert_equal [ 1, 50_000 ], [ listed.dig("meta", "count"), listed["data"].sole["paid_cents"] ]
    assert_nil listed["data"].sole["payments"]
    assert_equal 1, api(:get, "#{hh}/entries?kind=investment")["data"].size

    api(:post, "#{hh}/entries/#{entry["id"]}/reverse")
    assert_response :created
    shown = api(:get, "#{hh}/investments/#{stand["id"]}")["data"]
    assert_equal [ 0, 0, [] ], shown.values_at("paid_cents", "charges_cents", "payments")
    assert_equal 200_000, @income.reload.balance_cents

    edited = api(:patch, "#{hh}/investments/#{stand["id"]}", params: { name: "Stand 7001 Madokero", price_cents: 1_700_000, envelope_id: nil })
    assert_equal [ "Stand 7001 Madokero", 1_700_000, nil ], edited["data"].values_at("name", "price_cents", "envelope_id")

    assert_equal "archived", api(:delete, "#{hh}/investments/#{stand["id"]}").dig("data", "status")
    assert_empty api(:get, "#{hh}/investments")["data"]
    assert_equal 1, api(:get, "#{hh}/investments?status=archived")["data"].size
    refused = api(:post, "#{hh}/investments/#{stand["id"]}/pay", params: { amount: "5", envelope_id: @income.id })
    assert_response :unprocessable_entity
    assert_equal "ledger_error", refused.dig("error", "code")
    assert_equal "active", api(:post, "#{hh}/investments/#{stand["id"]}/reopen").dig("data", "status")
  end

  test "an open-ended investment has no price figures; bad input is refused" do
    shares = add!(name: "Unit trust", price: nil, monthly_payment: nil, target_on: nil)["data"]
    assert_equal [ false, nil, nil, nil ], shares.values_at("priced", "price_cents", "remaining_cents", "percent")
    api(:post, "#{hh}/investments/#{shares["id"]}/pay", params: { envelope_id: @income.id })
    assert_response :unprocessable_entity
    api(:post, "#{hh}/investments/#{shares["id"]}/pay", params: { amount: "5", envelope_id: @income.id, charges: "lots" })
    assert_response :bad_request
    api(:post, "#{hh}/investments/#{shares["id"]}/pay", params: { amount: "5", envelope_id: @income.id, charges: [ { name: "Tax" } ] })
    assert_response :bad_request
    api(:post, "#{hh}/investments", params: { payee: "Nobody" })
    assert_response :bad_request
    api(:get, "#{hh}/investments?status=sold")
    assert_response :bad_request
    assert_equal 0, @household.entries.where(kind: "investment").count
  end

  test "cost types: add, rename, archive and bring back" do
    made = api(:post, "#{hh}/charge_types", params: { name: "IMTT", category: "tax" })
    assert_response :created, made.inspect
    id = made.dig("data", "charge_type_id")
    api(:post, "#{hh}/charge_types", params: { name: "imtt" })
    assert_response :unprocessable_entity
    assert_equal "IMTT 2%", api(:patch, "#{hh}/charge_types/#{id}", params: { name: "IMTT 2%" }).dig("data", "name")
    assert api(:delete, "#{hh}/charge_types/#{id}").dig("data", "archived")
    assert_equal 8, api(:get, "#{hh}/charge_types")["data"].size
    assert_equal 9, api(:get, "#{hh}/charge_types?all=1")["data"].size
    assert_not api(:patch, "#{hh}/charge_types/#{id}", params: { archived: false }).dig("data", "archived")
  end

  test "another household's investment, envelope and cost type are a 404" do
    other = create_household(name: "Moyo family")
    theirs = other.investments.create!(name: "Their car", created_by: owner_of(other))
    api(:get, "#{hh}/investments/#{theirs.id}")
    assert_response :not_found
    api(:get, "#{hh(other)}/investments")
    assert_response :not_found
    stand = add!["data"]
    api(:post, "#{hh}/investments/#{stand["id"]}/pay", params: { amount: "5", envelope_id: env(other, "Groceries").id })
    assert_response :not_found
    api(:patch, "#{hh}/charge_types/#{ChargeType.for(other).first.id}", params: { name: "Mine" })
    assert_response :not_found
  end
end
