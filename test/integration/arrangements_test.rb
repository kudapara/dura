require "test_helper"
require "turbo/broadcastable/test_helper"

# Saving the envelope order from the web (BRIEF R10/R11): PATCH /arrange with
# the whole list, the /arrange page and its no-JavaScript arrows.
class ArrangementsTest < ActionDispatch::IntegrationTest
  include Turbo::Broadcastable::TestHelper # Turbo only adds it once Action Cable loads

  setup do
    @household = create_household(name: "Mutasa home")
    @kuda = owner_of(@household)
    @rudo = create_user("Rudo")
    @household.memberships.create!(user: @rudo, role: "member")
    @groceries, @transport, @gas, @airtime = LedgerTestHelper::PRESETS.map { |n| env(@household, n) }
  end

  def order = @household.envelopes.spendable.ordered.map(&:name)

  test "a member saves the whole order in one request; positions become 1..n" do
    sign_in_with_household(@rudo, @household)
    patch arrangement_path, params: { envelope_ids: [ @gas, @airtime, @groceries, @transport ].map(&:id) }
    assert_redirected_to root_path
    assert_equal [ "Gas", "Airtime & data", "Groceries", "Transport" ], order
    assert_equal [ 1, 2, 3, 4 ], @household.envelopes.spendable.ordered.map(&:position)
    assert_equal 1000, @household.envelopes.find_by!(kind: "piggy").position

    # Household-wide: the other member's table shows the same order.
    sign_out
    sign_in_with_household(@kuda, @household)
    get root_path
    names = css_select("section.tbl .slot").map { |slot| slot.text.squish }
    assert_match(/Gas.*Airtime.*Groceries.*Transport/, names.join(" | "))
  end

  test "a stale list is refused with the latest order and nothing is written" do
    sign_in_with_household(@kuda, @household)
    before = order
    @household.envelopes.create!(name: "Pharmacy", color: Envelope::COLORS.first)
    patch arrangement_path, params: { envelope_ids: [ @gas, @airtime, @groceries, @transport ].map(&:id) }
    # R10: the Arrange page comes back with the latest order and the message.
    assert_response :conflict
    assert_select "[role=alert]", text: "The envelopes changed. Here's the latest."
    assert_equal before + [ "Pharmacy" ], css_select(".arow .aname").map { it.children.first.text.strip }
    assert_equal before + [ "Pharmacy" ], order
  end

  test "someone else's envelope ids are refused and nothing is written" do
    theirs = create_household(name: "Theirs")
    their_before = theirs.envelopes.ordered.pluck(:id, :position)
    sign_in_with_household(@kuda, @household)
    before = order

    patch arrangement_path, params: { envelope_ids: theirs.envelopes.spendable.ordered.ids.reverse }
    assert_response :unprocessable_entity
    patch arrangement_path, params: { envelope_ids: [ env(theirs, "Gas").id, @airtime.id, @groceries.id, @transport.id, @gas.id ] }
    assert_response :unprocessable_entity
    assert_equal before, order
    assert_equal their_before, theirs.envelopes.ordered.pluck(:id, :position)
  end

  test "a non-member can't reorder a household; signed out goes to sign in" do
    outsider = create_user("Tendai")
    own = create_household(user: outsider, name: "Tendai's")
    sign_in_with_household(outsider, own)
    # The outsider's session can only reach their own household, so the
    # Mutasa ids are foreign there.
    patch arrangement_path, params: { envelope_ids: [ @gas, @airtime, @groceries, @transport ].map(&:id) }
    assert_response :unprocessable_entity
    assert_equal [ "Groceries", "Transport", "Gas", "Airtime & data" ], order
    sign_out

    patch arrangement_path, params: { envelope_ids: [ @gas, @airtime, @groceries, @transport ].map(&:id) }
    assert_redirected_to new_session_path
    assert_equal [ "Groceries", "Transport", "Gas", "Airtime & data" ], order
  end

  test "the Arrange page lists the envelopes in order with arrows, the style picker and Done" do
    sign_in_with_household(@rudo, @household)
    get arrangement_path
    assert_response :success
    assert_equal [ "Groceries", "Transport", "Gas", "Airtime & data" ], css_select(".arow .aname").map { it.children.first.text.strip }
    assert_equal [ @groceries, @transport, @gas, @airtime ].map { it.id.to_s }, css_select("input[name='envelope_ids[]']").map { it["value"] }
    assert_select "#table-style h3", text: "Table style"
    assert_select "button[name=nudge][value='#{@groceries.id}:up'][disabled]"
    assert_select "button[name=nudge][value='#{@airtime.id}:down'][disabled]"
    assert_select "button[name=nudge][value='#{@gas.id}:up']:not([disabled])"
    assert_select "button.btn.pri", text: "Done"
    assert_select ".arow", text: /Piggy/, count: 0
  end

  test "without JavaScript an arrow saves the list with that one step, with a page refresh" do
    sign_in_with_household(@kuda, @household)
    ids = [ @groceries, @transport, @gas, @airtime ].map(&:id)
    assert_turbo_stream_broadcasts([ @household, :ledger ], count: 1) do
      patch arrangement_path, params: { envelope_ids: ids, nudge: "#{@gas.id}:up" }
    end
    assert_redirected_to arrangement_path(anchor: "arrange-#{@gas.id}")
    assert_equal [ "Groceries", "Gas", "Transport", "Airtime & data" ], order

    ids = @household.envelopes.spendable.ordered.ids
    patch arrangement_path, params: { envelope_ids: ids, nudge: "#{@groceries.id}:up" } # already first: same order
    patch arrangement_path, params: { envelope_ids: ids, nudge: "#{@airtime.id}:down" } # already last
    assert_equal [ "Groceries", "Gas", "Transport", "Airtime & data" ], order
    patch arrangement_path, params: { envelope_ids: ids, nudge: "#{@groceries.id}:down" }
    assert_equal [ "Gas", "Groceries", "Transport", "Airtime & data" ], order
    assert_equal [ 1, 2, 3, 4 ], @household.envelopes.spendable.ordered.map(&:position)
  end

  test "the table header has an Arrange button and Settings links to it instead of arrows" do
    sign_in_with_household(@kuda, @household)
    get root_path
    assert_select ".sec a.arrange-btn[href='#{arrangement_path}']", text: "Arrange"

    get settings_section_path("household")
    assert_select ".set-list a[href='#{arrangement_path}']", text: "Arrange envelopes and groups"
    assert_select ".set-list button[aria-label^='Move']", count: 0
    get settings_section_path("appearance")
    assert_select "#table-style h2", text: "Table style"
  end

  test "one envelope: nothing to arrange, so no Arrange button" do
    solo = create_household(name: "Solo", envelopes: [ "Groceries" ])
    sign_in_with_household(owner_of(solo), solo)
    get root_path
    assert_select "a.arrange-btn", count: 0
  end
end
