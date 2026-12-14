require "test_helper"

# Envelope groups over the API (BRIEF R5-R8, R12): CRUD scoped to the token
# user's household, group_id on envelopes, the whole-arrangement save, and
# another household's ids as 404s that write nothing.
class EnvelopeGroupsApiTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(name: "Kitchen")
    @user = owner_of(@household)
    @groceries, @transport, @gas, @airtime = LedgerTestHelper::PRESETS.map { |n| env(@household, n) }
    @token = Session.issue_token!(user: @user, name: "Test agent").token

    @theirs = create_household(name: "Theirs")
    @their_group = @theirs.envelope_groups.create!(name: "Their bills")
    @their_gas = env(@theirs, "Gas")
  end

  def api(method, path, params: nil, headers: {}, token: @token)
    headers = headers.merge("Authorization" => "Bearer #{token}") if token
    send(method, "/api/v1#{path}", params: params, headers: headers, as: params.nil? ? nil : :json)
    response.parsed_body
  end

  def hh(path = "") = "/households/#{@household.id}#{path}"

  test "create, list, show, rename, delete; deleting ungroups and archives nothing" do
    bills = api(:post, hh("/envelope_groups"), params: { name: "Bills" })["data"]
    assert_response :created
    assert_equal({ "name" => "Bills", "position" => 1, "envelope_ids" => [], "envelope_count" => 0, "cash_cents" => 0 },
      bills.slice("name", "position", "envelope_ids", "envelope_count", "cash_cents"))
    kids = api(:post, hh("/envelope_groups"), params: { name: "Kids" }).dig("data", "id")

    cash_in!(@household, { @gas => 2_500, @transport => 1_000 })
    api(:patch, hh("/envelopes/#{@gas.id}"), params: { group_id: bills["id"] })
    assert_response :ok
    assert_equal bills["id"], response.parsed_body.dig("data", "group_id")
    api(:patch, hh("/envelopes/#{@transport.id}"), params: { group_id: bills["id"].to_s })

    list = api(:get, hh("/envelope_groups"))["data"]
    assert_equal [ "Bills", "Kids" ], list.map { it["name"] }
    assert_equal [ @transport.id, @gas.id ].sort, list.first["envelope_ids"].sort
    assert_equal [ 2, 3_500, "$35.00" ], list.first.values_at("envelope_count", "cash_cents", "cash")
    assert_equal "Kids", api(:get, hh("/envelope_groups/#{kids}")).dig("data", "name")

    assert_equal "Monthly bills", api(:patch, hh("/envelope_groups/#{bills["id"]}"), params: { name: "Monthly bills" }).dig("data", "name")

    # The table and the envelope list carry the grouping too.
    table = api(:get, "/households/#{@household.id}")["data"]
    assert_equal [ "Monthly bills", "Kids" ], table["groups"].map { it["name"] }
    assert_equal bills["id"], table["envelopes"].find { it["id"] == @gas.id }["group_id"]
    assert_nil table["envelopes"].find { it["kind"] == "piggy" }["group_id"]

    count = @household.envelopes.count
    deleted = api(:delete, hh("/envelope_groups/#{bills["id"]}"))["data"]
    assert_response :ok
    assert deleted["deleted"]
    assert_equal [ @gas.id, @transport.id ].sort, deleted["ungrouped_envelope_ids"]
    assert_equal count, @household.envelopes.count
    assert_equal 0, @household.envelopes.where.not(archived_at: nil).count
    assert_nil @gas.reload.envelope_group_id
    assert_equal 2_500, @gas.balance_cents
    assert_not EnvelopeGroup.exists?(bills["id"])
  end

  test "bad names are refused: too long or a duplicate in any case (422), blank (400)" do
    api(:post, hh("/envelope_groups"), params: { name: "Bills" })
    [ "x" * 31, "BILLS", " bills " ].each do |name|
      api(:post, hh("/envelope_groups"), params: { name: name })
      assert_response :unprocessable_entity, name
      assert_equal "invalid", response.parsed_body.dig("error", "code")
    end
    [ {}, { name: " " } ].each do |params|
      api(:post, hh("/envelope_groups"), params: params)
      assert_response :bad_request
    end
    assert_equal 1, @household.envelope_groups.count
  end

  test "envelopes take group_id on create and update; null takes it out" do
    bills = @household.envelope_groups.create!(name: "Bills")
    rent = api(:post, hh("/envelopes"), params: { name: "Rent", group_id: bills.id })["data"]
    assert_response :created
    assert_equal bills.id, rent["group_id"]

    api(:patch, hh("/envelopes/#{rent["id"]}"), params: { group_id: nil })
    assert_nil response.parsed_body.dig("data", "group_id")
    api(:patch, hh("/envelopes/#{rent["id"]}"), params: { group_id: bills.id })
    api(:patch, hh("/envelopes/#{rent["id"]}"), params: { group_id: "" })
    assert_nil Envelope.find(rent["id"]).envelope_group_id

    piggy = @household.envelopes.find_by!(kind: "piggy")
    api(:patch, hh("/envelopes/#{piggy.id}"), params: { group_id: bills.id })
    assert_response :unprocessable_entity
    assert_nil piggy.reload.envelope_group_id
  end

  test "another household's group is a 404 everywhere, and nothing is written" do
    count = Envelope.count
    api(:get, hh("/envelope_groups/#{@their_group.id}"))
    assert_response :not_found
    api(:patch, hh("/envelope_groups/#{@their_group.id}"), params: { name: "Mine now" })
    assert_response :not_found
    api(:delete, hh("/envelope_groups/#{@their_group.id}"))
    assert_response :not_found
    api(:post, hh("/envelopes"), params: { name: "Sneaky", group_id: @their_group.id })
    assert_response :not_found
    api(:patch, hh("/envelopes/#{@gas.id}"), params: { group_id: @their_group.id })
    assert_response :not_found

    assert_equal "Their bills", @their_group.reload.name
    assert_equal count, Envelope.count
    assert_nil @gas.reload.envelope_group_id

    # Their household's group endpoints aren't reachable at all.
    api(:get, "/households/#{@theirs.id}/envelope_groups")
    assert_response :not_found
    api(:post, "/households/#{@theirs.id}/envelope_groups", params: { name: "Hi" })
    assert_response :not_found
    assert_equal 1, @theirs.envelope_groups.count
  end

  test "order: the whole arrangement in one PUT; refreshes everyone once" do
    bills, kids = %w[Bills Kids].map { @household.envelope_groups.create!(name: it) }
    body = { groups: [ { id: kids.id, envelope_ids: [ @airtime.id ] }, { id: bills.id, envelope_ids: [ @gas.id, @transport.id ] } ],
             ungrouped_envelope_ids: [ @groceries.id ] }
    data = nil
    assert_turbo_stream_broadcasts([ @household, :ledger ], count: 1) do
      data = api(:put, hh("/envelope_groups/order"), params: body)["data"]
    end
    assert_response :ok
    assert_equal [ [ kids.id, [ @airtime.id ] ], [ bills.id, [ @gas.id, @transport.id ] ] ], data["groups"].map { [ it["id"], it["envelope_ids"] ] }
    assert_equal [ @groceries.id ], data["ungrouped_envelope_ids"]
    assert_equal [ @airtime.id, @gas.id, @transport.id, @groceries.id ], @household.envelopes.spendable.ordered.ids
  end

  test "order: stale is a 409 with the current ids; foreign ids are 422s; nothing is written" do
    bills = @household.envelope_groups.create!(name: "Bills")
    all = [ @groceries, @transport, @gas, @airtime ].map(&:id)
    kids = @household.envelope_groups.create!(name: "Kids") # added since the client read the groups

    api(:put, hh("/envelope_groups/order"), params: { groups: [ { id: bills.id, envelope_ids: [ @gas.id ] } ], ungrouped_envelope_ids: all - [ @gas.id ] },
      headers: { "Idempotency-Key" => "groups-1" })
    assert_response :conflict
    error = response.parsed_body["error"]
    assert_equal "arrangement_stale", error["code"]
    assert_equal [ bills.id, kids.id ], error.dig("details", "group_ids")
    assert_equal @household.envelopes.spendable.ordered.ids, error.dig("details", "envelope_ids")
    assert_not IdempotencyKey.exists?(key: "groups-1")

    groups = [ { id: bills.id, envelope_ids: [] }, { id: kids.id, envelope_ids: [] } ]
    [
      { groups: groups + [ { id: @their_group.id, envelope_ids: [] } ], ungrouped_envelope_ids: all },
      { groups: [ { id: bills.id, envelope_ids: [ @their_gas.id ] }, { id: kids.id } ], ungrouped_envelope_ids: all },
      { groups: "bills", ungrouped_envelope_ids: all }
    ].each do |body|
      api(:put, hh("/envelope_groups/order"), params: body)
      assert_response :unprocessable_entity, body.inspect
      assert_equal "invalid_envelope_ids", response.parsed_body.dig("error", "code")
    end
    api(:put, hh("/envelope_groups/order"), params: { ungrouped_envelope_ids: all })
    assert_response :bad_request

    # Their arrangement, sent to their household by me: 404.
    api(:put, "/households/#{@theirs.id}/envelope_groups/order",
      params: { groups: [ { id: @their_group.id, envelope_ids: @theirs.envelopes.spendable.ids } ], ungrouped_envelope_ids: [] })
    assert_response :not_found

    assert_equal [ nil ], @household.envelopes.distinct.pluck(:envelope_group_id)
    assert_equal [ 1, 2 ], [ bills.reload.position, kids.reload.position ]
    assert_equal [], @their_group.envelopes.to_a
  end

  test "the household export includes groups and each envelope's group" do
    bills = @household.envelope_groups.create!(name: "Bills")
    @gas.update!(envelope_group: bills)
    data = JSON.parse(Households::Export.new(@household).to_json)
    assert_equal [ { "id" => bills.id, "name" => "Bills", "position" => 1 } ], data["envelope_groups"]
    assert_equal bills.id, data["envelopes"].find { it["id"] == @gas.id }["envelope_group_id"]
    assert_nil data["envelopes"].find { it["id"] == @groceries.id }["envelope_group_id"]
    assert data["envelopes"].all? { it.key?("envelope_group_id") }
  end
end
