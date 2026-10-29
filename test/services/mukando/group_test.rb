require "test_helper"

# The group, its members and its rules: M2, M5, M6, M9, M11, M12, M13.
class MukandoGroupTest < ActiveSupport::TestCase
  setup { travel_to Time.zone.local(2026, 11, 1, 9) }
  teardown { travel_back }

  # --- R18 / M13 / T-4 ----------------------------------------------------------

  test "T-4: creating a group needs the closed-circle tick, stored with its time and version; no household is touched" do
    chipo = create_user("Chipo")
    args = { user: chipo, name: "Sisters circle", contribution_day: 5, group_consent: true }
    error = assert_raises(Mukando::Error) { Mukando::CreateGroup.call(**args, closed_circle: false) }
    assert_equal "Tick the box to confirm the group is only for people you invite.", error.message
    error = assert_raises(Mukando::Error) { Mukando::CreateGroup.call(**args, closed_circle: "1", group_consent: "0") }
    assert_equal "Tick the box to agree to what members of the group will see.", error.message
    assert_raises(Mukando::Error) { Mukando::CreateGroup.call(**args, contribution_day: 29, closed_circle: true) }

    assert_no_difference -> { Household.count } do
      group = Mukando::CreateGroup.call(**args, closed_circle: "1")
      assert_equal Consent::TERMS_VERSION, group.closed_circle_version
      assert_equal Time.current, group.closed_circle_confirmed_at
      assert group.keeper?(chipo)
      assert_equal Mukando::GROUP_START_CONSENT_VERSION, group.keeper.consent_version, "rulings 5.3A: the starter's own text"
      assert_equal [ chipo ], group.members.map(&:user)
    end

    no_consent = create_user("Tsitsi", consent: false)
    error = assert_raises(Mukando::Error) { Mukando::CreateGroup.call(**args, user: no_consent, closed_circle: true) }
    assert_equal "Agree to Dura's terms and privacy notice first.", error.message
  end

  # --- R19 / R50 / D-3 / M9: invites and joining ------------------------------

  test "D-3: an invite holds only an email, lapses after 30 days and is purged" do
    chipo = create_user("Chipo")
    group = Mukando::CreateGroup.call(user: chipo, name: "Sisters circle", contribution_day: 5, closed_circle: true, group_consent: true)
    assert_equal %w[created_at email expires_at group_id id invited_by_member_id token updated_at], Mukando::Invite.column_names.sort,
      "nothing about the invitee but her email"
    invite = Mukando::InviteMember.call(group: group, user: chipo, email: "  Tsitsi@Example.TEST ")
    assert_equal "tsitsi@example.test", invite.email
    assert_equal 30.days.from_now, invite.expires_at

    renewed = travel(10.days) { Mukando::InviteMember.call(group: group, user: chipo, email: "tsitsi@example.test") }
    assert_not Mukando::Invite.exists?(invite.id), "inviting again replaces the old link"
    assert_equal Time.current + 40.days, renewed.expires_at

    travel(39.days) { assert_equal 0, Mukando::PurgeInvitesJob.perform_now }
    travel(40.days) do
      assert_equal 1, Mukando::PurgeInvitesJob.perform_now
      assert_raises(ActiveRecord::RecordNotFound) { Mukando::Invite.find_live!(renewed.token) }
    end
    error = assert_raises(Mukando::Error) { Mukando::InviteMember.call(group: group, user: chipo, email: "not an email") }
    assert_equal "Enter a valid email address.", error.message
  end

  test "M9: a brand-new user with no household joins with her own consent tick; the invite is deleted" do
    group, users = mukando_group!(%w[Chipo])
    nyasha = create_user("Nyasha")
    assert_empty nyasha.households
    invite = Mukando::InviteMember.call(group: group, user: users["Chipo"], email: nyasha.email_address)

    error = assert_raises(Mukando::Error) { Mukando::Join.call(token: invite.token, user: nyasha, group_consent: false) }
    assert_equal "Tick the box to agree to what members of the group will see.", error.message
    no_core = create_user("Rudo", consent: false)
    assert_raises(Mukando::Error) { Mukando::Join.call(token: invite.token, user: no_core, group_consent: true) }

    member = Mukando::Join.call(token: invite.token, user: nyasha, group_consent: "1")
    assert_equal [ Mukando::GROUP_CONSENT_VERSION, Time.current, 2 ], [ member.consent_version, member.consented_at, member.position ]
    assert_not Mukando::Invite.exists?(invite.id)
    assert_empty nyasha.reload.households, "joining a group never creates a household"
    error = assert_raises(Mukando::Error) { Mukando::Join.call(token: invite.token, user: nyasha, group_consent: true) }
    assert_equal "This invite has expired or was already used. Ask the keeper for a new one.", error.message
    error = assert_raises(Mukando::Error) { Mukando::InviteMember.call(group: group, user: users["Chipo"], email: nyasha.email_address) }
    assert_equal "That person is already in Sisters circle.", error.message
    error = assert_raises(Mukando::Error) { Mukando::InviteMember.call(group: group, user: nyasha, email: "x@example.test") }
    assert_equal "Only the keeper of Sisters circle can do that.", error.message
  end

  test "R49 / L-6: at most 30 members" do
    group, users = mukando_group!(%w[Chipo])
    29.times { |i| join_group!(group, users["Chipo"], create_user("Member#{i}")) }
    assert_equal 30, group.active_members.count
    error = assert_raises(Mukando::Error) { Mukando::InviteMember.call(group: group, user: users["Chipo"], email: "one@more.test") }
    assert_equal "Sisters circle already has 30 members.", error.message
  end

  test "R50 / D-3: the keeper can record nothing about someone who has only been invited" do
    group, users = mukando_group!(%w[Chipo Tsitsi])
    chipo = users["Chipo"]
    cycle = start_cycle!(group, chipo)
    Mukando::InviteMember.call(group: group, user: chipo, email: "rudo@example.test")
    cash = location!(group, chipo, chipo, "Chipo — cash")
    stranger = create_user("Rudo")
    other_group, _ = mukando_group!(%w[Nyasha Rudo], name: "Other circle")
    outsider = other_group.members.last
    error = assert_raises(Mukando::Error) do
      Mukando::RecordContribution.call(group: group, user: chipo, member_id: outsider.id, month_index: 0, location_id: cash.id)
    end
    assert_equal "That person isn't a member of Sisters circle.", error.message
    assert_raises(Mukando::Error) { Mukando::AddLocation.call(group: group, user: chipo, holder_member_id: outsider.id, kind: "cash", label: "Rudo") }
    assert_nil group.member_for(stranger)
    assert_equal 0, cycle.entries.count
  end

  # --- M5 / M6: cycles and turns -------------------------------------------------

  test "M5: a cycle needs 2+ members, every member once in the order, and one month each" do
    group, users = mukando_group!(%w[Chipo])
    chipo = users["Chipo"]
    error = assert_raises(Mukando::Error) { start_cycle!(group, chipo) }
    assert_equal "A cycle needs at least 2 members.", error.message
    tsitsi = join_group!(group, chipo, create_user("Tsitsi"))
    ids = group.active_members.pluck(:id)
    assert_raises(Mukando::Error) { start_cycle!(group, chipo, order: [ ids.first ]) }
    assert_raises(Mukando::Error) { start_cycle!(group, chipo, order: [ ids.first, ids.first ]) }
    assert_raises(Mukando::Error) { start_cycle!(group, tsitsi, order: ids) }
    error = assert_raises(Mukando::Error) { start_cycle!(group, chipo, savings: 0, charge_bps: 500) }
    assert_equal "There's no loan charge without savings to lend from.", error.message

    cycle = start_cycle!(group, chipo, order: ids.reverse, month: Date.new(2026, 11, 20))
    assert_equal [ 2, Date.new(2026, 11, 5), 1 ], [ cycle.months, cycle.starts_on, cycle.number ]
    assert_equal [ "Tsitsi", "Chipo" ], cycle.turns.map { it.member.display_name }
    error = assert_raises(Mukando::Error) { start_cycle!(group, chipo) }
    assert_equal "Sisters circle already has a cycle running.", error.message

    rudo = join_group!(group, chipo, create_user("Rudo"))
    assert_not cycle.reload.participant?(mem(group, rudo)), "a member who joins mid-cycle waits for the next one"
  end

  test "M6: two members swap turns only when both agree, and never a month already paid out" do
    group, users = mukando_group!
    chipo, tsitsi, rudo = users.values_at("Chipo", "Tsitsi", "Rudo")
    cycle = start_cycle!(group, chipo)
    swap = Mukando::AskSwap.call(group: group, user: tsitsi, with_member_id: mem(group, rudo).id)
    assert_equal [ 1, 2 ], [ mem(group, tsitsi), mem(group, rudo) ].map { |m| cycle.turns.find_by(member: m).month_index }
    error = assert_raises(Mukando::Error) { Mukando::AnswerSwap.call(swap: swap, user: tsitsi, answer: "accepted") }
    assert_equal "This swap isn't yours to answer.", error.message
    assert_raises(Mukando::Error) { Mukando::AnswerSwap.call(swap: swap, user: chipo, answer: "accepted") }

    Mukando::AnswerSwap.call(swap: swap, user: rudo, answer: "accepted")
    assert_equal [ 2, 1 ], [ mem(group, tsitsi), mem(group, rudo) ].map { |m| cycle.turns.find_by(member: m).month_index }
    assert_equal "accepted", swap.reload.status
    assert_raises(Mukando::Error) { Mukando::AnswerSwap.call(swap: swap, user: rudo, answer: "declined") }

    cash = location!(group, chipo, chipo, "Chipo — cash")
    group.active_members.each { |m| contribute!(group, chipo, m.user, 0, cash) }
    confirm_everything!(group)
    Mukando::RecordPayout.call(group: group, user: chipo, month_index: 0, location_id: cash.id)
    error = assert_raises(Mukando::Error) { Mukando::AskSwap.call(group: group, user: rudo, with_member_id: mem(group, chipo).id) }
    assert_equal "Chipo's month has already been paid out.", error.message

    declined = Mukando::AskSwap.call(group: group, user: rudo, with_member_id: mem(group, users["Nyasha"]).id)
    Mukando::AnswerSwap.call(swap: declined, user: users["Nyasha"], answer: "declined")
    assert_equal 1, cycle.turns.find_by(member: mem(group, rudo)).month_index
  end

  # --- M12: keeper handover, leaving, pseudonymisation, export ---------------

  test "M12: the keeper role passes only when the new keeper accepts" do
    group, users = mukando_group!(%w[Chipo Tsitsi])
    chipo, tsitsi = users.values_at("Chipo", "Tsitsi")
    assert_raises(Mukando::Error) { Mukando::OfferKeeper.call(group: group, user: tsitsi, member_id: mem(group, tsitsi).id) }
    Mukando::OfferKeeper.call(group: group, user: chipo, member_id: mem(group, tsitsi).id)
    assert group.reload.keeper?(chipo), "still Chipo until Tsitsi accepts"
    Mukando::AnswerKeeperOffer.call(group: group, user: tsitsi, accept: false)
    assert_nil group.reload.keeper_offer
    Mukando::OfferKeeper.call(group: group, user: chipo, member_id: mem(group, tsitsi).id)
    Mukando::AnswerKeeperOffer.call(group: group, user: tsitsi, accept: true)
    assert group.reload.keeper?(tsitsi)
    assert_nil group.keeper_offer
  end

  test "M12 / D-6: leaving waits for the cycle to close, then pseudonymises; the keeper hands over first" do
    group, users = mukando_group!(%w[Chipo Tsitsi])
    chipo, tsitsi = users.values_at("Chipo", "Tsitsi")
    cycle = start_cycle!(group, chipo, savings: 0, charge_bps: 0)
    cash = location!(group, chipo, chipo, "Chipo — cash")
    contribution = contribute!(group, chipo, tsitsi, 0, cash, note: "Paid at church")
    error = assert_raises(Mukando::Error) { Mukando::Leave.call(group: group, user: tsitsi) }
    assert_equal "You can leave once this cycle has closed.", error.message
    error = assert_raises(Mukando::Error) { Mukando::Leave.call(group: group, user: chipo) }
    assert_equal "Hand the keeper role to another member first.", error.message

    csv = CSV.parse(Mukando::Export.new(mem(group, tsitsi)).to_csv, headers: true)
    assert_equal [ contribution.id.to_s ], csv.map { it["entry_id"] }
    assert_equal [ "contribution", "100.00", "pending", "pending", "Chipo", "Paid at church" ],
      csv.first.fields(*%w[kind amount status my_answer recorded_by note])
    assert_not_includes csv.to_s, chipo.email_address

    confirm!(contribution, tsitsi)
    contribute!(group, chipo, chipo, 0, cash)
    contribute!(group, chipo, chipo, 1, cash)
    contribute!(group, chipo, tsitsi, 1, cash)
    confirm_everything!(group)
    Mukando::RecordPayout.call(group: group, user: chipo, month_index: 0, location_id: cash.id)
    travel_to(Time.zone.local(2026, 12, 5, 9)) do
      Mukando::RecordPayout.call(group: group, user: chipo, month_index: 1, location_id: cash.id)
      confirm_everything!(group)
      Mukando::FinaliseShareOut.call(group: group, user: chipo)
    end
    assert cycle.reload.closed?

    left = Mukando::Leave.call(group: group, user: tsitsi)
    assert left.pseudonymised?
    assert_nil left.user_id
    assert_equal "Former member 2", left.display_name
    assert_nil group.member_for(tsitsi)
    assert_equal "Former member 2 paid in for month 1", contribution.reload.label
    assert_equal "Former member 2", Mukando::Export.new(mem(group, chipo)).entries.find { it.id == contribution.id }.member.display_name

    assert_difference -> { Mukando::Group.count } => -1, -> { Mukando::Entry.count } => -cycle.entries.count do
      assert_nil Mukando::Leave.call(group: group, user: chipo), "the last member leaving closes the group"
    end
  end
end
