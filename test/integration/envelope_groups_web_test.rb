require "test_helper"
require "turbo/broadcastable/test_helper"

# Envelope groups on the web (BRIEF R5-R8): the Groups table style, the group
# forms on /arrange, saving an arrangement in groups (with and without
# JavaScript) and the optional Group on the envelope form.
class EnvelopeGroupsWebTest < ActionDispatch::IntegrationTest
  include Turbo::Broadcastable::TestHelper
  include ActionView::RecordIdentifier

  setup do
    @household = create_household(name: "Mutasa home")
    @kuda = owner_of(@household)
    @groceries, @transport, @gas, @airtime = LedgerTestHelper::PRESETS.map { |n| env(@household, n) }
    cash_in!(@household, { @groceries => 5_000, @transport => 2_000, @gas => 1_000 })
  end

  def order = @household.envelopes.spendable.ordered.map(&:name)
  def section_names = css_select("details.tsec .tsec-name").map { it.text.strip }

  test "Groups style: one section per group in group order, header with count and cash, Other last" do
    bills = @household.envelope_groups.create!(name: "Bills")
    fun = @household.envelope_groups.create!(name: "Fun")
    empty = @household.envelope_groups.create!(name: "Kids")
    Envelopes::Arrange.call(household: @household,
      groups: [ { id: fun.id, envelope_ids: [ @airtime.id ] }, { id: bills.id, envelope_ids: [ @gas.id, @groceries.id ] }, { id: empty.id } ],
      ungrouped_ids: [ @transport.id ])
    @kuda.update!(table_style: "groups")
    sign_in_with_household(@kuda, @household)

    get root_path
    assert_select "section.tbl[data-table-style=groups][data-controller=tgroups]"
    assert_equal %w[Fun Bills Kids Other], section_names
    assert_select "##{dom_id(bills, :section)} .slot", count: 2
    assert_select "##{dom_id(bills, :section)} .tsec-meta##{dom_id(bills, :totals)}", text: "2 envelopes · $60 inside"
    assert_select "##{dom_id(empty, :section)} .tsec-none", text: /Nothing in Kids yet/
    assert_select "#envelope_group_other_section .slot", count: 1
    assert_select "#envelope_group_other_totals", text: "1 envelope · $20 inside"
    # Same cards as every style: the bills cards are Gas then Groceries, by table order.
    names = css_select("##{dom_id(bills, :section)} .slot").map { it["aria-label"][/\AOpen (.+) envelope/, 1] }
    assert_equal %w[Gas Groceries], names
    assert_select "details.tsec[open]", count: 4 # open on the server; collapsing is per device
  end

  test "Groups style with no groups: one line to make one, then the envelopes as neat cards" do
    @kuda.update!(table_style: "groups")
    sign_in_with_household(@kuda, @household)
    get root_path
    assert_select ".tgroups-empty a[href='#{arrangement_path(anchor: "groups")}']", text: "Make a group"
    assert_select "details.tsec", count: 0
    assert_select ".tgrid .slot", count: 4
  end

  test "a ledger change also refreshes the section totals, the same HTML for everyone" do
    bills = @household.envelope_groups.create!(name: "Bills")
    @gas.update!(envelope_group: bills)
    streams = capture_turbo_stream_broadcasts([ @household, :ledger ]) do
      Ledger::Broadcaster.new(@household.reload).broadcast
    end
    targets = streams.map { it["target"] }
    assert_includes targets, dom_id(bills, :totals)
    assert_includes targets, "envelope_group_other_totals"
    totals = streams.find { it["target"] == dom_id(bills, :totals) }
    assert_match "1 envelope · $10 inside", totals.to_html
  end

  test "no groups, no section broadcasts" do
    streams = capture_turbo_stream_broadcasts([ @household, :ledger ]) { Ledger::Broadcaster.new(@household).broadcast }
    assert_empty streams.select { it["target"].to_s.include?("totals") }
  end

  test "Done saves groups and order in one request from the form's fields" do
    bills = @household.envelope_groups.create!(name: "Bills")
    fun = @household.envelope_groups.create!(name: "Fun")
    sign_in_with_household(@kuda, @household)
    assert_turbo_stream_broadcasts([ @household, :ledger ], count: 1) do
      patch arrangement_path, params: {
        groups: { "0" => { id: fun.id, envelope_ids: [ @airtime.id ] }, "1" => { id: bills.id, envelope_ids: [ @gas.id, @groceries.id ] } },
        ungrouped_envelope_ids: [ @transport.id ]
      }
    end
    assert_redirected_to root_path
    assert_equal "Saved the order and the groups.", flash[:notice]
    assert_equal [ "Airtime & data", "Gas", "Groceries", "Transport" ], order
    assert_equal [ fun, bills ], @household.envelope_groups.ordered.to_a
    assert_equal bills.id, @gas.reload.envelope_group_id
    assert_nil @transport.reload.envelope_group_id
  end

  test "an empty group can be sent with only its id" do
    bills = @household.envelope_groups.create!(name: "Bills")
    sign_in_with_household(@kuda, @household)
    patch arrangement_path, params: { groups: { "0" => { id: bills.id } }, ungrouped_envelope_ids: [ @groceries, @transport, @gas, @airtime ].map(&:id) }
    assert_redirected_to root_path
    assert_equal 0, bills.envelopes.count
  end

  test "the Arrange page shows groups with their envelopes, the group forms, and Other last" do
    bills = @household.envelope_groups.create!(name: "Bills")
    @gas.update!(envelope_group: bills)
    sign_in_with_household(@kuda, @household)
    get arrangement_path
    assert_select ".arrange-page.has-groups"
    assert_select "#arrange-group-#{bills.id} input.gname[value=Bills][form=rename-group-#{bills.id}]"
    # Editable at rest on every device: a decorative pencil sits right after the field.
    assert_select "#arrange-group-#{bills.id} .gfield input.gname + svg.ico.gpen[aria-hidden=true]"
    assert_select "#arrange-group-#{bills.id} input[name='groups[0][id]'][value='#{bills.id}']"
    assert_select "#arrange-group-#{bills.id} input[name='groups[0][envelope_ids][]'][value='#{@gas.id}']"
    assert_equal [ @groceries, @transport, @airtime ].map { it.id.to_s }, css_select("input[name='ungrouped_envelope_ids[]']").map { it["value"] }
    assert_select "form#delete-group-#{bills.id}[data-turbo-confirm*='Envelopes in it move to Other']"
    assert_select "button.gdel[form=delete-group-#{bills.id}]"
    assert_select "#new-group-row input[form=new-group]"
    # The first row of the first group can't go up; the last of Other can't go down.
    assert_select "button[name=nudge][value='#{@gas.id}:up'][disabled]"
    assert_select "button[name=nudge][value='#{@groceries.id}:up']:not([disabled])"
    assert_select "button[name=nudge][value='#{@airtime.id}:down'][disabled]"
    assert_select "button[name=nudge][value='g#{bills.id}:up'][disabled]"
  end

  test "without JavaScript the arrows cross group edges and move groups" do
    bills = @household.envelope_groups.create!(name: "Bills")
    fun = @household.envelope_groups.create!(name: "Fun")
    @gas.update!(envelope_group: bills)
    sign_in_with_household(@kuda, @household)
    form = lambda do
      groups = @household.envelope_groups.ordered.each_with_index.to_h do |g, i|
        [ i.to_s, { id: g.id, envelope_ids: g.envelopes.spendable.ordered.ids } ]
      end
      { groups: groups, ungrouped_envelope_ids: @household.envelopes.spendable.where(envelope_group_id: nil).ordered.ids }
    end

    # Gas is last in Bills: down moves it to the top of the next group (Fun).
    patch arrangement_path, params: form.().merge(nudge: "#{@gas.id}:down")
    assert_redirected_to arrangement_path(anchor: "arrange-#{@gas.id}")
    assert_equal fun.id, @gas.reload.envelope_group_id
    # Groceries is first in Other: up moves it to the end of the last group.
    patch arrangement_path, params: form.().merge(nudge: "#{@groceries.id}:up")
    assert_equal [ @gas.id, @groceries.id ], fun.envelopes.spendable.ordered.ids
    # Fun moves above Bills.
    patch arrangement_path, params: form.().merge(nudge: "g#{fun.id}:up")
    assert_redirected_to arrangement_path(anchor: "arrange-group-#{fun.id}")
    assert_equal [ fun, bills ], @household.envelope_groups.ordered.to_a
    assert_equal [ "Gas", "Groceries", "Transport", "Airtime & data" ], order
  end

  test "a group deleted by someone else meanwhile: the latest page comes back, nothing written" do
    bills = @household.envelope_groups.create!(name: "Bills")
    sign_in_with_household(@kuda, @household)
    before = order
    params = { groups: { "0" => { id: bills.id, envelope_ids: [ @gas.id ] } }, ungrouped_envelope_ids: [ @airtime, @groceries, @transport ].map(&:id) }
    bills.destroy!
    patch arrangement_path, params: params
    assert_response :conflict
    assert_select "[role=alert]", text: "The envelopes changed. Here's the latest."
    assert_equal before, order
    assert_nil @gas.reload.envelope_group_id
  end

  test "make, rename and delete a group (Turbo Streams); deleting keeps every envelope" do
    sign_in_with_household(@kuda, @household)
    post envelope_groups_path, params: { envelope_group: { name: "  Bills  " } }, as: :turbo_stream
    assert_response :success
    bills = @household.envelope_groups.find_by!(name: "Bills")
    assert_select "turbo-stream[action=append][target=groups] template #arrange-group-#{bills.id}"
    assert_select "turbo-stream[action=append][target=group-forms] template form#delete-group-#{bills.id}"

    post envelope_groups_path, params: { envelope_group: { name: "bills" } }, as: :turbo_stream
    assert_response :unprocessable_entity
    assert_select "turbo-stream[target=new-group-row] template [role=alert]", text: /already a group/

    patch envelope_group_path(bills), params: { envelope_group: { name: "House bills" } }, as: :turbo_stream
    assert_response :success
    assert_equal "House bills", bills.reload.name
    patch envelope_group_path(bills), params: { envelope_group: { name: "x" * 31 } }, as: :turbo_stream
    assert_response :unprocessable_entity
    assert_select "turbo-stream[target=group-#{bills.id}-error] template p.err", text: /too long/

    @gas.update!(envelope_group: bills)
    @airtime.update!(envelope_group: bills)
    assert_no_difference -> { @household.envelopes.count } do
      delete envelope_group_path(bills), as: :turbo_stream
    end
    assert_response :success
    assert_not EnvelopeGroup.exists?(bills.id)
    assert_nil @gas.reload.envelope_group_id
    assert_not @gas.archived?
    assert_equal 4, @household.envelopes.spendable.count
  end

  test "without JavaScript the group forms redirect back to Arrange" do
    sign_in_with_household(@kuda, @household)
    post envelope_groups_path, params: { envelope_group: { name: "Kids" } }
    kids = @household.envelope_groups.find_by!(name: "Kids")
    assert_redirected_to arrangement_path(anchor: "arrange-group-#{kids.id}")
    post envelope_groups_path, params: { envelope_group: { name: "" } }
    assert_redirected_to arrangement_path(anchor: "groups")
    assert_match(/can't be blank/, flash[:alert])
    delete envelope_group_path(kids)
    assert_redirected_to arrangement_path(anchor: "groups")
    assert_equal "Deleted the Kids group. Its envelopes are under Other.", flash[:notice]
  end

  test "another household's group is a 404 everywhere and nothing is written (R8)" do
    theirs = create_household(name: "Theirs")
    their_group = theirs.envelope_groups.create!(name: "Theirs")
    sign_in_with_household(@kuda, @household)

    patch envelope_group_path(their_group), params: { envelope_group: { name: "Mine now" } }
    assert_response :not_found
    delete envelope_group_path(their_group)
    assert_response :not_found
    patch envelope_path(@gas), params: { envelope: { name: "Gas", envelope_group_id: their_group.id } }
    assert_response :not_found
    assert_equal "Theirs", their_group.reload.name
    assert_nil @gas.reload.envelope_group_id
  end

  test "the envelope form has an optional Group once the household has groups" do
    sign_in_with_household(@kuda, @household)
    get edit_envelope_path(@gas)
    assert_select "select#envelope_envelope_group_id", count: 0

    bills = @household.envelope_groups.create!(name: "Bills")
    get edit_envelope_path(@gas)
    assert_select "select#envelope_envelope_group_id option", text: "No group (Other)"
    assert_select "select#envelope_envelope_group_id option[value='#{bills.id}']", text: "Bills"

    patch envelope_path(@gas), params: { envelope: { name: "Gas", envelope_group_id: bills.id } }
    assert_redirected_to root_path
    assert_equal bills.id, @gas.reload.envelope_group_id
    patch envelope_path(@gas), params: { envelope: { name: "Gas", envelope_group_id: "" } }
    assert_nil @gas.reload.envelope_group_id

    post envelopes_path, params: { envelope: { name: "Rent", color: Envelope::COLORS.first, envelope_group_id: bills.id } }
    assert_equal bills.id, @household.envelopes.find_by!(name: "Rent").envelope_group_id
  end
end
