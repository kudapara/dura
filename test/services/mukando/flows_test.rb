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
    # $100.00 round + $60.00 savings a month: each sister saves $240.00 over the cycle.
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

    # F4: $400.00 moves from Chipo's cash to Tsitsi's EcoCash (both confirm),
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

    # F5 / AE10: $240.00 saved each, $80.00 charge earned: $260.00 each; Rudo still
    # has $100.00 of her loan open, so she gets $160.00.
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
    assert_equal "Tsitsi still owes $60.00. Record what she pays, or a write-off the group agrees to, first.", error.message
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

  test "M19 / M21: a loan she can't repay, written off, comes off the other members' lines in proportion; they confirm" do
    at [ 2026, 11 ]
    group, users = mukando_group!(%w[Chipo Tsitsi Rudo])
    chipo, tsitsi, rudo = users.values_at("Chipo", "Tsitsi", "Rudo")
    cycle = start_cycle!(group, chipo) # $100.00 round + $20.00 savings, 10% charge
    cash = location!(group, chipo, chipo, "Chipo — cash")
    pay_month!(group, chipo, 0, cash)
    loan = Mukando::RecordLoan.call(group: group, user: chipo, member_id: mem(group, rudo).id, principal_cents: 6_000, location_id: cash.id)
    confirm!(loan.disbursement, rudo) # $60.00 + $6.00 charge, never repaid
    Mukando::RecordPayout.call(group: group, user: chipo, month_index: 0, location_id: cash.id)
    error = assert_raises(Mukando::Error) { Mukando::RecordWriteOff.call(group: group, user: chipo, member_id: mem(group, rudo).id) }
    assert_equal "A write-off can be recorded from 5 Jan 2027, when the share-out is worked out.", error.message
    [ [ 2026, 12 ], [ 2027, 1 ] ].each_with_index do |month, i|
      at month
      pay_month!(group, chipo, i + 1, cash)
      payout = Mukando::RecordPayout.call(group: group, user: chipo, month_index: i + 1, location_id: cash.id)
      confirm!(payout, payout.member.user) if payout.pending?
    end

    cycle_book = group.book.cycle(cycle)
    assert_equal({ "Chipo" => 6_200, "Tsitsi" => 6_200, "Rudo" => -400 }, cycle_book.share_out.lines.to_h { [ it.member.display_name, it.net_cents ] })
    error = assert_raises(Mukando::Error) { Mukando::FinaliseShareOut.call(group: group, user: chipo) }
    assert_equal "Rudo still owes $4.00. Record what she pays, or a write-off the group agrees to, first.", error.message
    assert_raises(Mukando::Error) { Mukando::RecordWriteOff.call(group: group, user: tsitsi, member_id: mem(group, rudo).id) }
    error = assert_raises(Mukando::Error) { Mukando::RecordWriteOff.call(group: group, user: chipo, member_id: mem(group, tsitsi).id) }
    assert_equal "Tsitsi doesn't owe anything at the share-out.", error.message

    write_off = Mukando::RecordWriteOff.call(group: group, user: chipo, member_id: mem(group, rudo).id, note: "Agreed at our meeting")
    assert_equal [ "write_off", 400, "pending" ], [ write_off.kind, write_off.amount_cents, write_off.status ]
    # Both other members bear the pool's loss: the keeper's own is implicit, Rudo isn't asked.
    assert_equal({ "Chipo" => "confirmed", "Tsitsi" => "pending" }, write_off.confirmations.to_h { [ it.member.display_name, it.state ] })
    assert_nil write_off.from_location_id
    assert_nil write_off.to_location_id
    error = assert_raises(Mukando::Error) { Mukando::RecordWriteOff.call(group: group, user: chipo, member_id: mem(group, rudo).id) }
    assert_equal "Rudo doesn't owe anything at the share-out.", error.message, "never written off twice"

    # R23: waiting, it changes no line; finalising waits for it.
    share_out = group.book.cycle(cycle).share_out
    assert_equal [ 6_200, 6_200, -400 ], share_out.lines.map(&:net_cents)
    assert_equal [ write_off.id ], share_out.waiting_write_offs.map(&:id)
    assert_equal [ 6_000, 6_000, 0 ], Mukando::ShareOut.new(group.book.cycle(cycle), assume_confirmed: [ write_off ]).lines.map(&:net_cents),
      "what agreeing would mean"
    assert_raises(Mukando::Error) { Mukando::FinaliseShareOut.call(group: group, user: chipo) }
    pool = group.book.pool_total_cents
    assert_equal pool, share_out.total_cents

    confirm!(write_off, tsitsi)
    lines = group.book.cycle(cycle).share_out.lines
    assert_equal [ 6_000, 6_000, 0 ], lines.map(&:net_cents)
    assert_equal [ 0, 0, 400 ], lines.map(&:written_off_cents)
    assert_equal [ 200, 200, 0 ], lines.map(&:write_off_share_cents)
    assert_equal pool, lines.sum(&:net_cents), "the lines still add up to the pool"
    assert_equal 0, group.book.pool_total_cents - pool, "a write-off moves no money"

    Mukando::FinaliseShareOut.call(group: group, user: chipo)
    assert cycle.reload.closed?
    assert_equal({ "Chipo" => 6_000, "Tsitsi" => 6_000 },
      cycle.entries.where(kind: "share_out").includes(:member).group_by { it.member.display_name }.transform_values { it.sum(&:amount_cents) })
    assert_equal 0, cycle.loans.first.remaining_cents
    confirm_everything!(group)
    assert_equal 0, group.book.pool_total_cents
  end

  test "M19: a write-off splits by largest remainder and sums exactly; it's reversed like any entry" do
    weights = [ 6_201, 6_200, 3_100 ]
    shares = Mukando::ShareOut.largest_remainder(401, weights)
    assert_equal 401, shares.sum
    assert_equal [ 161, 160, 80 ], shares

    at [ 2026, 11 ]
    group, users = mukando_group!(%w[Chipo Tsitsi])
    chipo, tsitsi = users.values_at("Chipo", "Tsitsi")
    cycle = start_cycle!(group, chipo)
    cash = location!(group, chipo, chipo, "Chipo — cash")
    contribute!(group, chipo, chipo, 0, cash)
    confirm!(contribute!(group, chipo, tsitsi, 0, cash, round_cents: 0, savings_cents: 2_000), tsitsi)
    Mukando::RecordPayout.call(group: group, user: chipo, month_index: 0, location_id: cash.id)
    at [ 2026, 12 ]
    pay_month!(group, chipo, 1, cash)
    confirm!(Mukando::RecordPayout.call(group: group, user: chipo, month_index: 1, location_id: cash.id), tsitsi)
    write_off = Mukando::RecordWriteOff.call(group: group, user: chipo, member_id: mem(group, tsitsi).id)
    error = assert_raises(Mukando::Error) { dispute!(write_off, tsitsi, note: "I'll pay it") }
    assert_equal "This entry doesn't ask you to confirm it.", error.message, "she isn't asked: it's her debt"
    assert_empty write_off.confirmations.where(member: mem(group, tsitsi))
    assert write_off.reload.confirmed?, "with no one else to ask, the keeper's own agreement is the group's"
    assert_equal [ 4_000 + 10_000 - 6_000, 0 ], group.book.cycle(cycle).share_out.lines.map(&:net_cents)
    Mukando::Reverse.call(entry: write_off, user: chipo, note: "She paid instead")
    assert_equal [ 14_000, -6_000 ], group.book.cycle(cycle).share_out.lines.map(&:net_cents)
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
    assert_equal "Tsitsi's share-out has $40.00 not yet recorded.", error.message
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
    assert_equal "The share-out can be finalised from 5 Dec 2026.", error.message
  end

  # The S3 QA shots' group (shots 35-38): payout order Tsitsi, Chipo, Rudo;
  # Tsitsi borrowed $30.00 (+$3.00) and repaid $10.00; Rudo missed Chipo's month-2
  # round and paid no savings in months 1 and 3.
  def s3_shot_group!
    at [ 2026, 11 ], 10
    group, u = mukando_group!(%w[Chipo Tsitsi Rudo])
    chipo, tsitsi, rudo = u.values_at("Chipo", "Tsitsi", "Rudo")
    cycle = start_cycle!(group, chipo, order: [ tsitsi, chipo, rudo ].map { mem(group, it).id })
    cash = location!(group, chipo, chipo, "Chipo cash")
    eco = location!(group, chipo, tsitsi, "Tsitsi — EcoCash", kind: "account")
    contribute!(group, chipo, chipo, 0, cash)
    contribute!(group, chipo, tsitsi, 0, cash)
    contribute!(group, chipo, rudo, 0, cash, round_cents: 10_000, savings_cents: 0)
    confirm_everything!(group)
    loan = Mukando::RecordLoan.call(group: group, user: chipo, member_id: mem(group, tsitsi).id, principal_cents: 3_000, location_id: cash.id)
    confirm!(loan.disbursement, tsitsi)
    Mukando::RecordRepayment.call(group: group, user: chipo, loan_id: loan.id, amount_cents: 1_000, location_id: eco.id)
    Mukando::RecordHandover.call(group: group, user: chipo, from_location_id: cash.id, to_location_id: eco.id, amount_cents: 5_000)
    confirm_everything!(group)
    at [ 2026, 12 ], 6
    Mukando::RecordPayout.call(group: group, user: chipo, month_index: 0, location_id: cash.id, amount_cents: 26_000)
    Mukando::RecordPayout.call(group: group, user: chipo, month_index: 0, location_id: eco.id, amount_cents: 4_000)
    contribute!(group, chipo, chipo, 1, cash)
    contribute!(group, chipo, tsitsi, 1, cash)
    contribute!(group, chipo, rudo, 1, cash, round_cents: 0, savings_cents: 2_000) # misses Chipo's round
    confirm_everything!(group)
    Mukando::RecordPayout.call(group: group, user: chipo, month_index: 1, location_id: cash.id)
    at [ 2027, 1 ]
    contribute!(group, chipo, chipo, 2, cash)
    contribute!(group, chipo, tsitsi, 2, cash)
    contribute!(group, chipo, rudo, 2, cash, round_cents: 10_000, savings_cents: 0)
    confirm_everything!(group)
    Mukando::RecordPayout.call(group: group, user: chipo, month_index: 2, location_id: cash.id)
    confirm_everything!(group)
    [ group, cycle, chipo, tsitsi, rudo, cash, eco ]
  end

  test "M21: Rudo's unpaid round money to Chipo is borne by Chipo alone (the S3 shot numbers)" do
    group, cycle, chipo, _tsitsi, rudo, cash, eco = s3_shot_group!
    share_out = group.book.cycle(cycle).share_out
    by_name = ->(so) { so.lines.to_h { [ it.member.display_name, it.net_cents ] } }
    assert_equal({ "Tsitsi" => 3_829, "Chipo" => 16_128, "Rudo" => -7_957 }, by_name.(share_out))
    assert_equal 12_000, group.book.pool_total_cents
    assert_equal [ 16_128 + 3_829, 12_000, 7_957 ], [ share_out.payable_cents, group.book.pool_total_cents, share_out.owing_cents ]

    # Her own credits ($20.00 savings + $0.43 charges) go to her only debt, Chipo's month-2 round.
    rudo_m = mem(group, rudo)
    assert_equal [ [ mem(group, chipo).id, 1, 10_000 ] ], share_out.debts(rudo_m).map { [ it.creditor.id, it.month_index, it.cents ] }
    assert_equal [ [ mem(group, chipo).id, 7_957 ] ], share_out.unpaid_debts(rudo_m).map { [ it.creditor.id, it.cents ] }
    assert_equal({ mem(group, chipo).id => 7_957 }, share_out.write_off_bearers(rudo_m), "Tsitsi bears nothing")
    assert_equal [ "Chipo" ], share_out.round_creditors(rudo_m).map(&:display_name), "\"Round money she still owes Chipo\""
    assert_equal [ :round ], share_out.write_off_rules_for(rudo_m, mem(group, chipo))
    assert_equal({ "Tsitsi" => 3_829, "Chipo" => 8_171, "Rudo" => 0 },
      by_name.(Mukando::ShareOut.new(group.book.cycle(cycle), assume_write_off: [ rudo_m ])), "the keeper's preview")

    # Only the members who bear it are asked; here that's the keeper, whose agreement is implicit.
    write_off = Mukando::RecordWriteOff.call(group: group, user: chipo, member_id: rudo_m.id)
    assert_equal [ 7_957, "confirmed" ], [ write_off.amount_cents, write_off.status ]
    assert_equal [ "Chipo" ], write_off.confirmations.map { it.member.display_name }
    after = group.book.cycle(cycle).share_out
    assert_equal({ "Tsitsi" => 3_829, "Chipo" => 8_171, "Rudo" => 0 }, by_name.(after))
    assert_equal 12_000, after.total_cents, "the lines still sum to the pool"
    assert_equal [ 0, 7_957, 0 ], after.lines.map(&:write_off_share_cents)
    assert_equal [ "Chipo" ], after.write_off_bearer_members(rudo_m).map(&:display_name), "\"Written off by Chipo\""
    assert_equal [ write_off.id ], after.agreed_write_offs.map(&:id)

    # M21 #3: finalising records exactly the plan the ready screen shows.
    plan = Mukando::PaymentPlan.new(group.book, after.payable_lines)
    planned = plan.payments.map { [ it.member.display_name, it.location.label, it.cents ] }
    assert_equal [ [ "Tsitsi", "Chipo cash", 3_829 ], [ "Chipo", "Chipo cash", 6_171 ], [ "Chipo", "Tsitsi — EcoCash", 2_000 ] ], planned
    assert plan.covered?
    Mukando::FinaliseShareOut.call(group: group, user: chipo)
    recorded = cycle.entries.where(kind: "share_out").order(:id).includes(:member, :from_location)
      .map { [ it.member.display_name, it.from_location.label, it.amount_cents ] }
    assert_equal planned, recorded
    assert_equal [ 3_829, 8_171, 0 ], cycle.reload.share_out["lines"].map { it["net_cents"] }
    assert_equal [ cash.id, eco.id ].sort, cycle.entries.where(kind: "share_out").distinct.pluck(:from_location_id).sort
    confirm_everything!(group)
    assert_equal 0, group.book.pool_total_cents
  end

  test "M21: her credits settle the pool first; the loan's unpaid rest comes off the other positive lines, the round off its recipient" do
    at [ 2026, 11 ]
    group, users = mukando_group!(%w[Chipo Tsitsi Rudo])
    chipo, tsitsi, rudo = users.values_at("Chipo", "Tsitsi", "Rudo")
    cycle = start_cycle!(group, chipo) # Chipo, Tsitsi, Rudo
    cash = location!(group, chipo, chipo, "Chipo — cash")
    pay_month!(group, chipo, 0, cash)
    confirm!(Mukando::RecordLoan.call(group: group, user: chipo, member_id: mem(group, rudo).id, principal_cents: 6_000, location_id: cash.id).disbursement, rudo)
    Mukando::RecordPayout.call(group: group, user: chipo, month_index: 0, location_id: cash.id)
    at [ 2026, 12 ]
    contribute!(group, chipo, chipo, 1, cash)
    contribute!(group, chipo, tsitsi, 1, cash)
    contribute!(group, chipo, rudo, 1, cash, round_cents: 0, savings_cents: 2_000) # misses Tsitsi's round
    confirm_everything!(group)
    confirm!(Mukando::RecordPayout.call(group: group, user: chipo, month_index: 1, location_id: cash.id), tsitsi)
    at [ 2027, 1 ]
    pay_month!(group, chipo, 2, cash)
    confirm!(Mukando::RecordPayout.call(group: group, user: chipo, month_index: 2, location_id: cash.id), rudo)

    share_out = group.book.cycle(cycle).share_out
    rudo_m = mem(group, rudo)
    assert_equal [ 6_200, 16_200, -10_400 ], share_out.lines.map(&:net_cents)
    # $62.00 of credits: all to the pool's $66.00, so $4.00 of the loan and Tsitsi's $100.00 stay unpaid.
    assert_equal [ [ nil, 400 ], [ "Tsitsi", 10_000 ] ], share_out.unpaid_debts(rudo_m).map { [ it.creditor&.display_name, it.cents ] }
    # $4.00 by largest remainder over 62 : 162 = $1.11 : $2.89; Tsitsi also bears her own $100.00.
    assert_equal({ mem(group, chipo).id => 111, mem(group, tsitsi).id => 10_289 }, share_out.write_off_bearers(rudo_m))
    assert_equal [ :pool, :round ], share_out.write_off_rules_for(rudo_m, mem(group, tsitsi)), "Tsitsi's card states both rules"
    assert_equal [ :pool ], share_out.write_off_rules_for(rudo_m, mem(group, chipo))

    write_off = Mukando::RecordWriteOff.call(group: group, user: chipo, member_id: rudo_m.id)
    assert_equal({ "Chipo" => "confirmed", "Tsitsi" => "pending" }, write_off.confirmations.to_h { [ it.member.display_name, it.state ] })
    confirm!(write_off, tsitsi)
    lines = group.book.cycle(cycle).share_out.lines
    assert_equal [ 6_089, 5_911, 0 ], lines.map(&:net_cents)
    assert_equal group.book.pool_total_cents, lines.sum(&:net_cents)
  end

  test "Nick after 3b: a write-off counts at finalise only while the same members bear it" do
    at [ 2026, 11 ]
    group, users = mukando_group!(%w[Chipo Tsitsi Rudo])
    chipo, tsitsi, rudo = users.values_at("Chipo", "Tsitsi", "Rudo")
    cycle = start_cycle!(group, chipo)
    cash = location!(group, chipo, chipo, "Chipo — cash")
    pay_month!(group, chipo, 0, cash)
    loan = Mukando::RecordLoan.call(group: group, user: chipo, member_id: mem(group, rudo).id, principal_cents: 6_000, location_id: cash.id)
    confirm!(loan.disbursement, rudo)
    Mukando::RecordPayout.call(group: group, user: chipo, month_index: 0, location_id: cash.id)
    at [ 2026, 12 ]
    contribute!(group, chipo, chipo, 1, cash)
    contribute!(group, chipo, tsitsi, 1, cash)
    contribute!(group, chipo, rudo, 1, cash, round_cents: 0, savings_cents: 2_000)
    confirm_everything!(group)
    confirm!(Mukando::RecordPayout.call(group: group, user: chipo, month_index: 1, location_id: cash.id), tsitsi)
    at [ 2027, 1 ]
    pay_month!(group, chipo, 2, cash)
    confirm!(Mukando::RecordPayout.call(group: group, user: chipo, month_index: 2, location_id: cash.id), rudo)

    rudo_m = mem(group, rudo)
    write_off = Mukando::RecordWriteOff.call(group: group, user: chipo, member_id: rudo_m.id)
    confirm!(write_off, tsitsi)
    assert group.book.cycle(cycle).share_out.same_bearers?(write_off), "Chipo and Tsitsi bear it and both agreed"

    # Rudo then repays the $4.00 of her loan the write-off had spread over
    # Chipo and Tsitsi: now only Tsitsi (her missed round) would bear it.
    confirm!(Mukando::RecordRepayment.call(group: group, user: chipo, loan_id: loan.id, amount_cents: 400, location_id: cash.id), rudo)
    share_out = group.book.cycle(cycle).share_out
    assert_equal({ mem(group, tsitsi).id => 10_000 }, share_out.write_off_bearers(rudo_m, write_off.amount_cents))
    assert_not share_out.same_bearers?(write_off)
    error = assert_raises(Mukando::Error) { Mukando::FinaliseShareOut.call(group: group, user: chipo) }
    assert_equal "Shares changed since the write-off for Rudo was agreed. Reverse it and record it again.", error.message
    assert_equal "open", cycle.reload.status

    # Reversed and recorded again for what she owes now: only Tsitsi is asked, then it finalises.
    Mukando::Reverse.call(entry: write_off, user: chipo)
    again = Mukando::RecordWriteOff.call(group: group, user: chipo, member_id: rudo_m.id)
    assert_equal [ 10_000, [ "Tsitsi" ] ], [ again.amount_cents, again.confirmations.map { it.member.display_name } ]
    confirm!(again, tsitsi)
    Mukando::FinaliseShareOut.call(group: group, user: chipo)
    assert_equal "closed", cycle.reload.status
  end
end
