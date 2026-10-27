require "test_helper"
require "turbo/broadcastable/test_helper"

# Saving the envelope order from the web (BRIEF R10/R11): PATCH /arrange with
# the whole list, and the Settings up/down arrows, which use the same service.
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
    assert_redirected_to settings_path(anchor: "envelopes")
    assert_equal "The envelopes changed. Here's the latest.", flash[:alert]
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

  test "Settings up/down arrows move one step through the same save, with a page refresh" do
    sign_in_with_household(@kuda, @household)
    assert_turbo_stream_broadcasts([ @household, :ledger ], count: 1) do
      patch envelope_path(@gas, move: "up")
    end
    assert_redirected_to settings_path(anchor: "envelopes")
    assert_equal [ "Groceries", "Gas", "Transport", "Airtime & data" ], order

    patch envelope_path(@groceries, move: "up") # already first: no-op
    patch envelope_path(@airtime, move: "down") # already last: no-op
    assert_equal [ "Groceries", "Gas", "Transport", "Airtime & data" ], order
    patch envelope_path(@groceries, move: "down")
    assert_equal [ "Gas", "Groceries", "Transport", "Airtime & data" ], order
    assert_equal [ 1, 2, 3, 4 ], @household.envelopes.spendable.ordered.map(&:position)
  end
end
