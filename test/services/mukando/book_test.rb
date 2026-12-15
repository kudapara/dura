require "test_helper"

# The book: entries, confirmations, disputes, reversals, custody, payouts,
# loans and what is owed (M3, M4, M5, M7; R21–R31, R41; AE6, AE7).
class MukandoBookTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 11, 5, 9) # month 1's contribution day
    @group, @users = mukando_group!
    @chipo, @tsitsi, @rudo, @nyasha = @users.values_at(*MukandoTestHelper::SISTERS)
    @cycle = start_cycle!(@group, @chipo) # $100.00 round + $20.00 savings, 10% charge; order Chipo, Tsitsi, Rudo, Nyasha
    @cash = location!(@group, @chipo, @chipo, "Chipo — cash")
    @ecocash = location!(@group, @chipo, @tsitsi, "Tsitsi — EcoCash", kind: "account")
    @rudo_cash = location!(@group, @chipo, @rudo, "Rudo — cash")
  end

  teardown { travel_back }

  def book = @group.book
  def cycle_book = book.cycle(@cycle)

  test "AE6 / R23: a pending contribution stays out of confirmed totals and shows as waiting" do
    entry = contribute!(@group, @chipo, @tsitsi, 0, @cash, round_cents: 4_000, savings_cents: 1_000)
    assert entry.pending?
    assert_equal [ [ "Tsitsi", "pending" ] ], entry.confirmations.map { [ it.member.display_name, it.state ] }
    assert_equal 0, book.pool_total_cents
    assert_equal 0, book.balance_cents(@cash)
    assert_equal 5_000, book.pool_waiting_cents
    assert_equal 5_000, book.waiting_change_cents(@cash)
    row = cycle_book.month(0).rows.find { it.member.user == @tsitsi }
    assert_equal [ 0, 4_000, 1_000 ], [ row.paid_cents, row.round_waiting_cents, row.savings_waiting_cents ]

    confirm!(entry, @tsitsi)
    assert entry.reload.confirmed?
    assert_equal 5_000, book.pool_total_cents
    assert_equal 5_000, book.balance_cents(@cash)
    assert_pool_adds_up(@group)
  end

  test "M4: the recorder's own involvement is confirmed at once" do
    entry = contribute!(@group, @chipo, @chipo, 0, @cash)
    assert entry.confirmed?
    assert_equal [ [ "Chipo", "confirmed" ] ], entry.confirmations.map { [ it.member.display_name, it.state ] }
    assert_equal 12_000, book.pool_total_cents
  end

  test "K2 / R21: only the keeper records; only the member involved confirms" do
    error = assert_raises(Mukando::Error) { contribute!(@group, @tsitsi, @tsitsi, 0, @cash) }
    assert_equal "Only the keeper of Sisters circle can do that.", error.message
    entry = contribute!(@group, @chipo, @tsitsi, 0, @cash)
    error = assert_raises(Mukando::Error) { confirm!(entry, @rudo) }
    assert_equal "This entry doesn't ask you to confirm it.", error.message
    assert_raises(Mukando::Error) { confirm!(entry, create_user("Stranger")) }
  end

  test "R24: a dispute flags the entry to the keeper; she reverses and re-records, nothing edited in place" do
    wrong = contribute!(@group, @chipo, @tsitsi, 0, @cash, note: "Cash at the stokvel meeting")
    assert_raises(Mukando::Error) { dispute!(wrong, @tsitsi, note: " ") }
    dispute!(wrong, @tsitsi, note: "I paid into EcoCash, not cash")
    assert wrong.reload.disputed?
    assert_equal [ wrong ], @group.flagged_entries.to_a
    assert_equal 0, book.pool_total_cents, "a disputed entry never counts"

    error = assert_raises(Mukando::Error) { Mukando::Reverse.call(entry: wrong, user: @tsitsi) }
    assert_equal "Only the keeper of Sisters circle can do that.", error.message
    reversal = Mukando::Reverse.call(entry: wrong, user: @chipo, note: "Tsitsi paid by EcoCash")
    assert wrong.reload.reversed?
    assert_equal [ "reversal", "confirmed", wrong.id ], [ reversal.kind, reversal.status, reversal.reverses_id ]
    assert_equal "Cash at the stokvel meeting", wrong.note, "the original is kept as it was"
    assert_empty @group.flagged_entries
    assert_raises(Mukando::Error) { Mukando::Reverse.call(entry: wrong, user: @chipo) }
    assert_raises(Mukando::Error) { Mukando::Reverse.call(entry: reversal, user: @chipo) }
    assert_raises(Mukando::Error) { confirm!(wrong, @tsitsi) }

    right = contribute!(@group, @chipo, @tsitsi, 0, @ecocash)
    confirm!(right, @tsitsi)
    assert_equal({ @ecocash.id => 12_000 }, book.location_balances.select { |_, c| c.nonzero? })
    assert_pool_adds_up(@group)
  end

  test "a member who disputed can still confirm once it's cleared up; a confirmation is final" do
    entry = contribute!(@group, @chipo, @tsitsi, 0, @cash)
    dispute!(entry, @tsitsi)
    confirm!(entry, @tsitsi, note: "Found my receipt")
    assert entry.reload.confirmed?
    error = assert_raises(Mukando::Error) { dispute!(entry, @tsitsi) }
    assert_equal "You already confirmed this.", error.message
  end

  test "D-8: entry and confirmation notes are encrypted at rest" do
    entry = contribute!(@group, @chipo, @tsitsi, 0, @cash, note: "Tsitsi's bonus money")
    dispute!(entry, @tsitsi, note: "Wrong month, this was for December")
    raw_entry = Mukando::Entry.connection.select_value("SELECT note FROM mukando_entries WHERE id = #{entry.id}")
    raw_confirmation = Mukando::Entry.connection.select_value("SELECT note FROM mukando_confirmations WHERE entry_id = #{entry.id}")
    assert_not_includes raw_entry, "bonus"
    assert_not_includes raw_confirmation, "December"
    assert_equal "Tsitsi's bonus money", entry.reload.note
    assert_equal "Wrong month, this was for December", entry.confirmations.first.note
  end

  test "M5 / R41: contributions split into round and savings, late ones go to their month, never more than owed" do
    travel_to Time.zone.local(2026, 12, 6, 9) # month 2 has started
    late = contribute!(@group, @chipo, @nyasha, 0, @cash, round_cents: 10_000, savings_cents: 0)
    confirm!(late, @nyasha)
    error = assert_raises(Mukando::Error) { contribute!(@group, @chipo, @nyasha, 0, @cash, round_cents: 1, savings_cents: 0) }
    assert_match(/more than Nyasha still owes for month 1 \(\$0\.00 round, \$20\.00 savings\)/, error.message)
    contribute!(@group, @chipo, @nyasha, 0, @cash) # the rest: $20.00 savings
    assert_raises(Mukando::Error) { contribute!(@group, @chipo, @nyasha, 0, @cash) }
    assert_raises(Mukando::Error) { contribute!(@group, @chipo, @nyasha, 4, @cash) }

    position = cycle_book.position(mem(@group, @rudo))
    assert_equal [ 20_000, 4_000 ], [ position.round_owed_cents, position.savings_owed_cents ], "two months due, none paid"
    assert_equal [ 2, Date.new(2027, 1, 5) ], [ position.payout_month_index, position.payout_due_on ]
    nyasha = cycle_book.position(mem(@group, @nyasha))
    assert_equal [ 10_000, 4_000, 10_000, 2_000 ],
      [ nyasha.round_owed_cents, nyasha.savings_owed_cents, nyasha.contributed_cents, nyasha.contributed_waiting_cents ]
  end

  test "F3 / R25: the month shows who paid and who's missing; the pot is the confirmed round money" do
    [ @chipo, @tsitsi, @rudo ].each { contribute!(@group, @chipo, it, 0, @cash) }
    confirm!(@cycle.entries.find_by(member: mem(@group, @tsitsi)), @tsitsi)
    month = cycle_book.month(0)
    assert_equal "Chipo", month.recipient.display_name
    assert_equal %w[Chipo Tsitsi], month.paid_rows.map { it.member.display_name }
    assert_equal %w[Rudo Nyasha], month.missing_rows.map { it.member.display_name }
    assert_equal 20_000, month.pot_cents, "Rudo's unconfirmed $100.00 isn't in the pot yet"

    error = assert_raises(Mukando::Error) { Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 0, location_id: @cash.id, amount_cents: 30_000) }
    assert_equal "Month 1's pot has $200.00 confirmed and not yet paid out.", error.message
    payout = Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 0, location_id: @cash.id)
    assert_equal [ 20_000, "confirmed", "Chipo" ], [ payout.amount_cents, payout.status, payout.member.display_name ]
    assert_equal 0, cycle_book.month(0).left_cents

    confirm!(@cycle.entries.find_by(member: mem(@group, @rudo), kind: "contribution"), @rudo)
    late = Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 0, location_id: @cash.id)
    assert_equal 10_000, late.amount_cents, "a late round payment goes to the same month's recipient"
    assert_pool_adds_up(@group)
  end

  test "AE7 / R31: a handover moves balances only once both custodians confirm" do
    [ @rudo, @tsitsi ].each { confirm!(contribute!(@group, @chipo, it, 0, @rudo_cash), it) }
    handover = Mukando::RecordHandover.call(group: @group, user: @chipo, from_location_id: @rudo_cash.id,
      to_location_id: @ecocash.id, amount_cents: 20_000)
    assert_equal %w[Rudo Tsitsi], handover.confirmations.map { it.member.display_name }
    assert_equal [ 24_000, 0 ], [ book.balance_cents(@rudo_cash), book.balance_cents(@ecocash) ]
    confirm!(handover, @rudo)
    assert_equal [ 24_000, 0 ], [ book.balance_cents(@rudo_cash), book.balance_cents(@ecocash) ], "Tsitsi hasn't confirmed"
    assert_equal 4_000, book.available_cents(@rudo_cash), "but the $200.00 can't leave Rudo's cash twice"
    confirm!(handover, @tsitsi)
    assert_equal [ 4_000, 20_000 ], [ book.balance_cents(@rudo_cash), book.balance_cents(@ecocash) ]
    assert_equal 24_000, book.pool_total_cents, "a handover leaves the pool unchanged"
    error = assert_raises(Mukando::Error) do
      Mukando::RecordHandover.call(group: @group, user: @chipo, from_location_id: @rudo_cash.id, to_location_id: @cash.id, amount_cents: 5_000)
    end
    assert_equal "Rudo — cash holds $40.00 that can leave it.", error.message
    assert_pool_adds_up(@group)
  end

  test "M7: lendable is confirmed savings plus repayments less loans out, never round money; L-6 only cycle members borrow" do
    @group.active_members.each { contribute!(@group, @chipo, it.user, 0, @cash) }
    assert_equal 2_000, cycle_book.lendable_cents, "only Chipo's own savings are confirmed so far"
    confirm_everything!(@group)
    assert_equal 8_000, cycle_book.lendable_cents
    error = assert_raises(Mukando::Error) { Mukando::RecordLoan.call(group: @group, user: @chipo, member_id: mem(@group, @rudo).id, principal_cents: 8_001, location_id: @cash.id) }
    assert_equal "The pool can lend $80.00 (savings and repayments only).", error.message

    loan = Mukando::RecordLoan.call(group: @group, user: @chipo, member_id: mem(@group, @rudo).id, principal_cents: 5_000,
      location_id: @cash.id, note: "School fees")
    assert_equal [ 5_000, 1_000, 500, 5_500, @cycle.ends_on, "pending" ],
      [ loan.principal_cents, loan.charge_bps, loan.charge_cents, loan.total_cents, loan.due_on, loan.state ]
    assert_equal 3_000, cycle_book.lendable_cents, "a pending loan already holds its money"
    assert_equal [ "Money lent", "$50.00" ], loan.disclosure_lines.first
    assert_equal [ "Amount paid to borrower", "$50.00" ], loan.disclosure_lines.second
    assert_equal [ "Interest rate (flat)", "10%, about 39% a year (APR)" ], loan.disclosure_lines.third
    assert loan.high_annual_rate?, "C-1: 39% a year is above 5%"

    error = assert_raises(Mukando::Error) { Mukando::RecordRepayment.call(group: @group, user: @chipo, loan_id: loan.id, amount_cents: 100, location_id: @cash.id) }
    assert_equal "That loan isn't open.", error.message
    confirm!(loan.disbursement, @rudo)
    assert loan.reload.open?
    repayment = Mukando::RecordRepayment.call(group: @group, user: @chipo, loan_id: loan.id, amount_cents: 2_000, location_id: @rudo_cash.id)
    assert_equal 5_500, loan.reload.remaining_cents, "unconfirmed repayments don't count"
    error = assert_raises(Mukando::Error) { Mukando::RecordRepayment.call(group: @group, user: @chipo, loan_id: loan.id, amount_cents: 3_501, location_id: @cash.id) }
    assert_equal "Rudo has $35.00 left to repay.", error.message
    confirm!(repayment, @rudo)
    assert_equal 3_500, loan.reload.remaining_cents
    assert_equal 5_000, cycle_book.lendable_cents, "repayments (charge included) can be lent again"

    outsider_group, = mukando_group!(%w[Tendai Farai], name: "Other")
    assert_raises(Mukando::Error) do
      Mukando::RecordLoan.call(group: @group, user: @chipo, member_id: outsider_group.members.last.id, principal_cents: 100, location_id: @cash.id)
    end
    latecomer = join_group!(@group, @chipo, create_user("Farai"))
    error = assert_raises(Mukando::Error) do
      Mukando::RecordLoan.call(group: @group, user: @chipo, member_id: mem(@group, latecomer).id, principal_cents: 100, location_id: @cash.id)
    end
    assert_equal "Farai isn't part of this cycle.", error.message
    assert_pool_adds_up(@group)
  end

  test "M7: no savings, no loans" do
    group, users = mukando_group!(%w[Tendai Farai], name: "Round only")
    start_cycle!(group, users["Tendai"], savings: 0, charge_bps: 0)
    cash = location!(group, users["Tendai"], users["Tendai"], "Tendai — cash")
    error = assert_raises(Mukando::Error) do
      Mukando::RecordLoan.call(group: group, user: users["Tendai"], member_id: mem(group, users["Farai"]).id, principal_cents: 100, location_id: cash.id)
    end
    assert_equal "This cycle has no savings pool, so there are no loans.", error.message
  end

  test "reversals that would break the book are refused" do
    paid = @group.active_members.map { contribute!(@group, @chipo, it.user, 0, @cash) }
    confirm_everything!(@group)
    payout = Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 0, location_id: @cash.id)
    error = assert_raises(Mukando::Error) { Mukando::Reverse.call(entry: paid.last, user: @chipo) }
    assert_equal "Month 1's pot was already paid out. Reverse the payout first.", error.message
    Mukando::Reverse.call(entry: payout, user: @chipo)
    loan = Mukando::RecordLoan.call(group: @group, user: @chipo, member_id: mem(@group, @tsitsi).id, principal_cents: 8_000, location_id: @cash.id)
    error = assert_raises(Mukando::Error) { Mukando::Reverse.call(entry: paid.last, user: @chipo) }
    assert_equal "These savings have been lent out. Reverse the loan first.", error.message
    confirm!(loan.disbursement, @tsitsi)
    repayment = Mukando::RecordRepayment.call(group: @group, user: @chipo, loan_id: loan.id, amount_cents: 100, location_id: @cash.id)
    error = assert_raises(Mukando::Error) { Mukando::Reverse.call(entry: loan.disbursement, user: @chipo) }
    assert_equal "Reverse this loan's repayments first.", error.message
    Mukando::Reverse.call(entry: repayment, user: @chipo)
    Mukando::Reverse.call(entry: loan.reload.disbursement, user: @chipo)
    assert loan.reload.void?
    Mukando::Reverse.call(entry: paid.last, user: @chipo)
    assert_equal 36_000, book.pool_total_cents
    assert_pool_adds_up(@group)
  end

  test "R30: location balances always sum to the pool total, whatever is recorded, confirmed, disputed or reversed" do
    srand(20_261_029)
    locations = [ @cash, @ecocash, @rudo_cash ]
    members = @group.active_members.to_a
    120.times do |step|
      travel_to(Time.zone.local(2026, 11, 5, 9) + (step / 30).months) if (step % 30).zero?
      begin
        case rand(8)
        when 0, 1
          m = members.sample
          contribute!(@group, @chipo, m.user, rand(@cycle.months), locations.sample,
            round_cents: rand(0..5_000), savings_cents: rand(1..1_000))
        when 2
          Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: rand(@cycle.months), location_id: locations.sample.id)
        when 3
          Mukando::RecordLoan.call(group: @group, user: @chipo, member_id: members.sample.id, principal_cents: rand(100..3_000), location_id: locations.sample.id)
        when 4
          loan = @cycle.loans.reload.select(&:open?).sample
          Mukando::RecordRepayment.call(group: @group, user: @chipo, loan_id: loan.id, amount_cents: rand(1..loan.unrecorded_cents), location_id: locations.sample.id) if loan&.unrecorded_cents&.positive?
        when 5
          from, to = locations.sample(2)
          Mukando::RecordHandover.call(group: @group, user: @chipo, from_location_id: from.id, to_location_id: to.id, amount_cents: rand(1..3_000))
        when 6
          c = Mukando::Confirmation.pending.joins(:entry).where(mukando_entries: { group_id: @group.id }).order("RANDOM()").first
          (rand(5).zero? ? dispute!(c.entry, c.member.user) : confirm!(c.entry, c.member.user)) if c
        when 7
          entry = @group.entries.standing.order("RANDOM()").first
          Mukando::Reverse.call(entry: entry, user: @chipo) if entry
        end
      rescue Mukando::Error
        # refused (not enough money, nothing owed, ...): the book is unchanged
      end
      book = assert_pool_adds_up(@group)
      locations.each { assert_operator book.balance_cents(it), :>=, 0, "#{it.label} went below zero at step #{step}" }
      assert_operator book.cycle(@cycle).lendable_cents, :>=, 0
    end
    assert_operator @group.entries.count, :>, 30, "the walk recorded a real book"
  end
end
