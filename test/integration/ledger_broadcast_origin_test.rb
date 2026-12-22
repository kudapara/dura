require "test_helper"
require "turbo/broadcastable/test_helper"

# A ledger write renders once in the tab that made it: that tab applies its own
# Turbo Stream response (shared/ledger_success), and the household broadcast
# tags the same table parts with the submitting fetch's X-Turbo-Request-Id so
# lib/stream_dedupe.js drops them there. Every other tab, the partner's
# included, gets the broadcast on the shared household stream as before.
class LedgerBroadcastOriginTest < ActionDispatch::IntegrationTest
  include Turbo::Broadcastable::TestHelper
  include ActionView::RecordIdentifier

  REQUEST_ID = "4f1c8d2e-0b6a-4c1e-9a77-acting-tab"
  FRAME = { "Turbo-Frame" => "sheet", "Accept" => "text/vnd.turbo-stream.html, text/html",
            "X-Turbo-Request-Id" => REQUEST_ID }.freeze

  setup do
    @household = create_household
    @user = owner_of(@household)
    @groceries = env(@household, "Groceries")
    cash_in!(@household, { @groceries => 5_000 })
    @bills = @household.envelope_groups.create!(name: "Bills")
    @groceries.update!(envelope_group: @bills)
    sign_in_as @user
  end

  test "a spend's table broadcasts carry the acting request's id; the response covers every tagged part" do
    streams = capture_turbo_stream_broadcasts([ @household, :ledger ]) do
      post spends_path, headers: FRAME, params: { spend: { amount: "12", envelope_id: @groceries.id } }
    end
    assert_response :success

    tagged, untagged = streams.partition { it["request-id"] }
    assert tagged.all? { it["request-id"] == REQUEST_ID }
    tagged_targets = tagged.map { it["target"] }
    assert_includes tagged_targets, dom_id(@groceries, :card)
    assert_includes tagged_targets, dom_id(@bills, :totals)
    assert_includes tagged_targets, "table_header"

    # Not in the response, so the acting tab still needs them from the broadcast.
    # A spend's "Tari recorded a spend" now comes from its notification, on the
    # other members' own streams (Notifications::Live), not from here.
    assert_equal %w[prepend], untagged.map { it["action"] }.sort

    # The tab that drops the tagged broadcasts gets each of those parts here.
    response_targets = Nokogiri::HTML5.fragment(response.body).css("turbo-stream").map { it["target"] }
    assert_empty tagged_targets - response_targets, "the response must render everything the acting tab skips"
  end

  test "no Turbo request id (another device's API call, a job), no tag: everyone renders the broadcast" do
    streams = capture_turbo_stream_broadcasts([ @household, :ledger ]) do
      Ledger::Broadcaster.new(@household, request_id: nil).broadcast
    end
    assert streams.any?
    assert streams.none? { it["request-id"] }
  end
end
