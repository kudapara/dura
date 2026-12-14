require "application_system_test_case"

# The Record sheet's payout form (S3 handoff Next): picking another month
# refreshes that month's pot line, the recipient's name and the amount,
# unless the keeper has typed her own amount.
class MukandoPayoutFormTest < ApplicationSystemTestCase
  setup do
    travel_to Time.zone.local(2026, 12, 6, 12)
    @group, @u = mukando_group!(%w[Chipo Tsitsi Rudo])
    @chipo, @tsitsi, @rudo = @u.values_at("Chipo", "Tsitsi", "Rudo")
    @chipo.update!(tour_seen_at: Time.current)
    start_cycle!(@group, @chipo, order: [ @tsitsi, @chipo, @rudo ].map { mem(@group, it).id })
    cash = location!(@group, @chipo, @chipo, "Chipo cash")
    # Month 1: everyone paid ($300.00 pot). Month 2: only Tsitsi so far ($100.00).
    [ @chipo, @tsitsi, @rudo ].each { |u| e = contribute!(@group, @chipo, u, 0, cash); confirm!(e, u) if e.pending? }
    confirm!(contribute!(@group, @chipo, @tsitsi, 1, cash), @tsitsi)
  end

  teardown { travel_back }

  test "changing the month refreshes the pot line, the name and the amount" do
    sign_in_through_ui @chipo
    visit mukando_group_record_path(@group, kind: "payout")
    assert_selector "#mk-pot-line", text: "Month 2's pot has $100.00 confirmed and not yet paid out."
    assert_selector "label[for=record_amount]", text: "How much did Chipo get?"
    assert_field "record_amount", with: "100"

    select "Month 1 (5 Nov 2026): Tsitsi", from: "record_month_index"
    assert_selector "#mk-pot-line", text: "Month 1's pot has $300.00 confirmed and not yet paid out."
    assert_selector "label[for=record_amount]", text: "How much did Tsitsi get?"
    assert_field "record_amount", with: "300"

    fill_in "record_amount", with: "250"
    select "Month 3 (5 Jan 2027): Rudo", from: "record_month_index"
    assert_selector "#mk-pot-line", text: "Month 3's pot has $0.00 confirmed and not yet paid out."
    assert_field "record_amount", with: "250" # her own amount stays
  end
end
