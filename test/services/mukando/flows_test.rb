require "test_helper"

# End-to-end flows F3–F5 (requirements doc), AE10, and the share-out rules
# (M8): late payments, negative lines, settlement of loans.
class MukandoFlowsTest < ActiveSupport::TestCase
  teardown { travel_back }

  def at(month, day = 5) = travel_to(Time.zone.local(*month, day, 9))

  # Everyone pays month `index` into `location`, each confirms her own (F3).
  def pay_month!(group, keeper, index, location)
    group.active_members.map { contribute!(group, keeper, it.user, index, location) }.each do |entry|
      confirm!(entry, entry.member.user) if entry.pending?
    end
  end

  test "F3 / F4 / F5 / AE10: a whole cycle, a loan, a handover and the share-out" do
    at [ 2026, 11 ]
    group, users = mukando_group!
    chipo, tsitsi, rudo, nyasha = users.values_at(*MukandoTestHelper::SISTERS)
    # $100 round + $60 savings a month: each sister saves $240 over the cycle.
    cycle = start_cycle!(group, chipo, savings: 6_000, charge_bps: 2_000)
    cash = location!(group, chipo, chipo, "Chipo — cash")
    ecocash = location!(group, chipo, tsitsi, "Tsitsi — EcoCash", kind: "account")

    # F3, month 1: each sister pays, the keeper records where it landed, each
    # confirms; the recipient (Chipo) gets the pot.
    entries = group.active_members.map { contribute!(group, chipo, it.user, 0, cash) }
    assert_equal [ "confirmed", "pending", "pending", "pending" ], entries.map(&:status)
    assert_equal 16_000, group.book.pool_total_cents, "only Chipo's own payment is confirmed"
    entries.drop(1).each { confirm!(it, it.member.user) }
    month = group.book.cycle(cycle).month(0)
    assert_equal [ 4, 0, 40_000 ], [ month.paid_rows.size, month.missing_rows.size, month.pot_cents ]
    Mukando::RecordPayout.call(group: group, user: chipo, month_index: 0, location_id: cash.id)
    assert_equal 24_000, group.book.pool_total_cents, "the savings stay"

    # Month 2: Tsitsi's turn.
    at [ 2026, 12 ]
    pay_month!(group, chipo, 1, cash)
    payout = Mukando::RecordPayout.call(group: group, user: chipo, month_index: 1, location_id: cash.id)
    assert payout.pending?
    confirm!(payout, tsitsi)

    # F4: $400 moves from Chipo's cash to Tsitsi's EcoCash (both confirm),
    # then Rudo borrows it from there and confirms.
    handover = Mukando::RecordHandover.call(group: group, user: chipo, from_location_id: cash.id, to_location_id: ecocash.id, amount_cents: 40_000)
    assert_equal [ "confirmed", "pending" ], handover.confirmations.map(&:state), "Chipo, the recorder, holds the cash"
    confirm!(handover, tsitsi)
    loan = Mukando::RecordLoan.call(group: group, user: chipo, member_id: mem(group, rudo).id, principal_cents: 40_000, location_id: ecocash.id)
    assert_equal [ 8_000, 48_000, Date.new(2027, 2, 5) ], [ loan.charge_cents, loan.total_cents, loan.due_on ]
    confirm!(loan.disbursement, rudo)
    assert_equal 8_000, group.book.cycle(cycle).lendable_cents
    assert_pool_adds_up(group)

    at [ 2027, 1 ]
    pay_month!(group, chipo, 2, cash)
    confirm!(Mukando::RecordPayout.call(group: group, user: chipo, month_index: 2, location_id: cash.id), rudo)
    confirm!(Mukando::RecordRepayment.call(group: group, user: chipo, loan_id: loan.id, amount_cents: 20_000, location_id: cash.id), rudo)

    at [ 2027, 2 ]
    pay_month!(group, chipo, 3, cash)
    confirm!(Mukando::RecordPayout.call(group: group, user: chipo, month_index: 3, location_id: cash.id), nyasha)
    confirm!(Mukando::RecordRepayment.call(group: group, user: chipo, loan_id: loan.id, amount_cents: 18_000, location_id: cash.id), rudo)
    assert_equal 10_000, loan.reload.remaining_cents

    # R32: Rudo's own position before the share-out.
    position = group.book.cycle(cycle).position(mem(group, rudo))
    assert_equal [ 64_000, 0, 10_000, 16_000 ],
      [ position.contributed_cents, position.owed_cents, position.loan_owed_cents, position.expected_share_out_cents ]

    # F5 / AE10: $240 saved each, $80 charge earned: $260 each; Rudo still
    # has $100 of her loan open, so she gets $160.
    share_out = group.book.cycle(cycle).share_out
    assert_equal 8_000, share_out.interest_cents
    assert_equal({ "Chipo" => 26_000, "Tsitsi" => 26_000, "Rudo" => 16_000, "Nyasha" => 26_000 },
      share_out.lines.to_h { [ it.member.display_name, it.net_cents ] })
    assert_equal group.book.pool_total_cents, share_out.total_cents, "the lines add up to the pool"
    rudo_line = share_out.line_for(mem(group, rudo))
    assert_equal [ 24_000, 2_000, 10_000, 0 ], [ rudo_line.savings_in_cents, rudo_line.interest_cents, rudo_line.loan_owed_cents, rudo_line.missed_savings_cents ]

    assert_raises(Mukando::Error) { Mukando::FinaliseShareOut.call(group: group, user: tsitsi) }
    cycle_closed = Mukando::FinaliseShareOut.call(group: group, user: chipo)
    assert cycle_closed.closed?
    assert_equal 26_000, cycle_closed.share_out["lines"].find { it["member_id"] == mem(group, chipo).id }["net_cents"]
    assert_equal 10_000, loan.reload.settled_from_share_cents
    assert_equal [ 0, "repaid" ], [ loan.remaining_cents, loan.state ]
    share_outs = cycle.entries.where(kind: "share_out").order(:id)
    assert_equal 94_000, share_outs.sum(:amount_cents)
    assert_equal({ "Chipo" => "confirmed", "Tsitsi" => "pending", "Rudo" => "pending", "Nyasha" => "pending" },
      share_outs.to_h { [ it.member.display_name, it.status ] })

    # Each member confirms what she received; the pool is empty.
    confirm_everything!(group)
    book = assert_pool_adds_up(group)
    assert_equal 0, book.pool_total_cents
    assert_equal [ 0, 0 ], [ book.balance_cents(cash), book.balance_cents(ecocash) ]
    error = assert_raises(Mukando::Error) { contribute!(group, chipo, tsitsi, 0, cash) }
    assert_equal "Sisters circle has no cycle running.", error.message

    # A new cycle can start with new rules (R44).
    at [ 2027, 3 ]
    next_cycle = start_cycle!(group, chipo, round: 15_000, savings: 0, charge_bps: 0, month: Date.new(2027, 3, 1))
    assert_equal [ 2, 15_000, 0 ], [ next_cycle.number, next_cycle.round_cents, next_cycle.savings_cents ]
  end

  test "M8: missed round money comes off the share and goes to that month's recipient; a negative line blocks finalising" do
    at [ 2026, 11 ]
    group, users = mukando_group!(%w[Chipo Tsitsi])
    chipo, tsitsi = users.values_at("Chipo", "Tsitsi")
    cycle = start_cycle!(group, chipo) # Chipo month 1, Tsitsi month 2
    cash = location!(group, chipo, chipo, "Chipo — cash")
    contribute!(group, chipo, chipo, 0, cash)
    confirm!(contribute!(group, chipo, tsitsi, 0, cash, round_cents: 0, savings_cents: 2_000), tsitsi) # misses the round
    Mukando::RecordPayout.call(group: group, user: chipo, month_index: 0, location_id: cash.id)

    at [ 2026, 12 ]
    pay_month!(group, chipo, 1, cash)
    confirm!(Mukando::RecordPayout.call(group: group, user: chipo, month_index: 1, location_id: cash.id), tsitsi)

    share_out = group.book.cycle(cycle).share_out
    chipo_line, tsitsi_line = share_out.lines
    assert_equal [ 4_000, 10_000, 14_000 ], [ chipo_line.savings_in_cents, chipo_line.round_due_in_cents, chipo_line.net_cents ]
    assert_equal [ 4_000, 10_000, -6_000, 6_000 ],
      [ tsitsi_line.savings_in_cents, tsitsi_line.round_owed_cents, tsitsi_line.net_cents, tsitsi_line.still_owes_cents ]
    error = assert_raises(Mukando::Error) { Mukando::FinaliseShareOut.call(group: group, user: chipo) }
    assert_equal "Tsitsi still owes $60. Record what she pays first.", error.message
    assert cycle.reload.open?

    # She pays the month-1 round late; it's recorded against month 1 and
    # becomes Chipo's, through the share-out (or a payout).
    confirm!(contribute!(group, chipo, tsitsi, 0, cash), tsitsi)
    chipo_line, tsitsi_line = group.book.cycle(cycle).share_out.lines
    assert_equal [ 10_000, 0, 14_000 ], [ chipo_line.pot_due_cents, chipo_line.round_due_in_cents, chipo_line.net_cents ]
    assert_equal 4_000, tsitsi_line.net_cents
    Mukando::FinaliseShareOut.call(group: group, user: chipo)
    confirm_everything!(group)
    assert_equal 0, group.book.pool_total_cents
  end

  test "M8: a finalised share-out line can be disputed, reversed and re-recorded, never above the line" do
    at [ 2026, 11 ]
    group, users = mukando_group!(%w[Chipo Tsitsi])
    chipo, tsitsi = users.values_at("Chipo", "Tsitsi")
    cycle = start_cycle!(group, chipo)
    cash = location!(group, chipo, chipo, "Chipo — cash")
    pay_month!(group, chipo, 0, cash)
    Mukando::RecordPayout.call(group: group, user: chipo, month_index: 0, location_id: cash.id)
    at [ 2026, 12 ]
    pay_month!(group, chipo, 1, cash)
    confirm!(Mukando::RecordPayout.call(group: group, user: chipo, month_index: 1, location_id: cash.id), tsitsi)
    Mukando::FinaliseShareOut.call(group: group, user: chipo)

    line = cycle.entries.find_by(kind: "share_out", member: mem(group, tsitsi))
    dispute!(line, tsitsi, note: "I took it from my EcoCash, not from Chipo")
    Mukando::Reverse.call(entry: line, user: chipo)
    error = assert_raises(Mukando::Error) do
      Mukando::RecordShareOut.call(group: group, user: chipo, cycle: cycle, member_id: mem(group, tsitsi).id, location_id: cash.id, amount_cents: 4_001)
    end
    assert_equal "Tsitsi's share-out has $40 not yet recorded.", error.message
    again = Mukando::RecordShareOut.call(group: group, user: chipo, cycle: cycle, member_id: mem(group, tsitsi).id, location_id: cash.id, amount_cents: 4_000)
    confirm!(again, tsitsi)
    assert_equal 0, group.book.pool_total_cents
    assert_pool_adds_up(group)
  end

  test "before the last month the share-out can't be finalised" do
    at [ 2026, 11 ]
    group, users = mukando_group!(%w[Chipo Tsitsi])
    start_cycle!(group, users["Chipo"])
    error = assert_raises(Mukando::Error) { Mukando::FinaliseShareOut.call(group: group, user: users["Chipo"]) }
    assert_equal "The share-out can be finalised from December 05, 2026.", error.message
  end
end
