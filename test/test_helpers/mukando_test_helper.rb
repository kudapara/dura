# Builders for mukando tests. Fictional people only (Chipo, Tsitsi, Rudo,
# Nyasha). Groups are made through the real services, as people make them.
module MukandoTestHelper
  SISTERS = %w[Chipo Tsitsi Rudo Nyasha].freeze

  # The first name is the keeper. Returns [group, { "Chipo" => user, ... }].
  def mukando_group!(names = SISTERS, day: 5, name: "Sisters circle")
    keeper = create_user(names.first)
    group = Mukando::CreateGroup.call(user: keeper, name: name, contribution_day: day, closed_circle: true, group_consent: true)
    users = { names.first => keeper }
    names.drop(1).each { |n| users[n] = join_group!(group, keeper, create_user(n)) }
    [ group.reload, users ]
  end

  def join_group!(group, keeper, user)
    invite = Mukando::InviteMember.call(group: group, user: keeper, email: user.email_address)
    Mukando::Join.call(token: invite.token, user: user, group_consent: true)
    user
  end

  def mem(group, user) = group.members.find_by(user_id: user.id)

  # Rules: $100.00 round + $20.00 savings a month, 10% loan charge, payout order as
  # given (default: join order).
  def start_cycle!(group, keeper, round: 10_000, savings: 2_000, charge_bps: 1_000, month: Date.new(2026, 11, 1), order: nil)
    Mukando::StartCycle.call(group: group, user: keeper, round_cents: round, savings_cents: savings,
      loan_charge_bps: charge_bps, month: month, order: order || group.active_members.pluck(:id), loan_charge_acknowledged: true)
  end

  def location!(group, keeper, holder, label, kind: "cash")
    Mukando::AddLocation.call(group: group, user: keeper, holder_member_id: mem(group, holder).id, kind: kind, label: label)
  end

  def contribute!(group, keeper, user, month_index, location, **opts)
    Mukando::RecordContribution.call(group: group, user: keeper, member_id: mem(group, user).id,
      month_index: month_index, location_id: location.id, **opts)
  end

  def confirm!(entry, user, note: nil) = Mukando::Decide.confirm(entry: entry, user: user, note: note)
  def dispute!(entry, user, note: "That isn't right") = Mukando::Decide.dispute(entry: entry, user: user, note: note)

  # Every pending confirmation in the group, answered yes by its own person.
  def confirm_everything!(group)
    Mukando::Confirmation.joins(:entry).where(state: "pending", mukando_entries: { group_id: group.id }).includes(:entry, :member).find_each do |c|
      Mukando::Decide.confirm(entry: c.entry, user: c.member.user)
    end
  end

  # R30: every location's balance adds up to the pool total, confirmed and waiting.
  def assert_pool_adds_up(group)
    book = group.book
    assert_equal book.pool_total_cents, book.location_balances.values.sum, "confirmed location balances != pool total"
    assert_equal book.pool_waiting_cents, book.location_balances(book.waiting).values.sum, "waiting changes != pool waiting"
    book
  end
end
