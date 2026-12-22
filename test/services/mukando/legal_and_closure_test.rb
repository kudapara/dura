require "test_helper"

# Legal's conditions at the model level (M17: C-2 to C-9), account closure
# and the walls between mukando and the rest of Dura (M1, M11, M12).
class MukandoLegalAndClosureTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 11, 5, 9)
    @group, @users = mukando_group!
    @chipo, @tsitsi, @rudo, @nyasha = @users.values_at(*MukandoTestHelper::SISTERS)
  end

  teardown { travel_back }

  def start!(**opts) = start_cycle!(@group, @chipo, **opts)

  # --- C-2 / T-5 ------------------------------------------------------------------

  test "C-2: a loan charge above 0 needs the keeper's T-5 tick, stored with time and version" do
    ids = @group.active_members.pluck(:id)
    args = { group: @group, user: @chipo, round_cents: 10_000, savings_cents: 2_000, month: Date.new(2026, 11, 1), order: ids }
    error = assert_raises(Mukando::Error) { Mukando::StartCycle.call(**args, loan_charge_bps: 1_000) }
    assert_equal "Tick the box to confirm you've read the note about the loan charge.", error.message
    cycle = Mukando::StartCycle.call(**args, loan_charge_bps: 1_000, loan_charge_acknowledged: "1")
    assert_equal [ Time.current, "dura-mukando-2026-10-29" ], [ cycle.loan_charge_acknowledged_at, cycle.loan_charge_acknowledged_version ]
    assert_equal 3_900, cycle.start_annual_equivalent_bps, "10% from 5 Nov to 5 Feb: the P2 cycle-start {apr_start}"
  end

  test "C-2: no charge, no tick needed (and none stored)" do
    cycle = Mukando::StartCycle.call(group: @group, user: @chipo, round_cents: 10_000, savings_cents: 2_000, loan_charge_bps: 0,
      month: Date.new(2026, 11, 1), order: @group.active_members.pluck(:id))
    assert_nil cycle.loan_charge_acknowledged_at
  end

  # --- C-3: no fines ----------------------------------------------------------------

  test "C-3: paying late costs nothing extra; a loan's total never grows" do
    cycle = start!
    cash = location!(@group, @chipo, @chipo, "Chipo — cash")
    @group.active_members.each { contribute!(@group, @chipo, it.user, 0, cash) }
    confirm_everything!(@group)
    loan = Mukando::RecordLoan.call(group: @group, user: @chipo, member_id: mem(@group, @rudo).id, principal_cents: 8_000, location_id: cash.id)
    confirm!(loan.disbursement, @rudo)
    travel_to Time.zone.local(2027, 6, 1, 9) # months past every due date
    assert loan.reload.overdue?
    assert_equal 8_800, loan.remaining_cents
    late = contribute!(@group, @chipo, @nyasha, 2, cash)
    assert_equal cycle.contribution_cents, late.amount_cents
    assert_equal 0, cycle.reload.entries.where.not(kind: Mukando::Entry::KINDS).count
    assert_not_includes Mukando::Entry::KINDS.join, "fine"
  end

  # --- C-4 / C-5: invites and joining ----------------------------------------------

  test "C-4: an invite is deleted on decline or cancel" do
    invite = Mukando::InviteMember.call(group: @group, user: @chipo, email: "farai@example.test")
    assert Mukando::DeclineInvite.call(token: invite.token)
    assert_not Mukando::Invite.exists?(invite.id)
    assert_not Mukando::DeclineInvite.call(token: invite.token)

    invite = Mukando::InviteMember.call(group: @group, user: @chipo, email: "farai@example.test")
    assert_raises(Mukando::Error) { Mukando::CancelInvite.call(group: @group, user: @tsitsi, invite_id: invite.id) }
    Mukando::CancelInvite.call(group: @group, user: @chipo, invite_id: invite.id)
    assert_not Mukando::Invite.exists?(invite.id)
  end

  test "C-5: the join consent is stored with version, time and IP, and a copy is available" do
    farai = create_user("Farai")
    invite = Mukando::InviteMember.call(group: @group, user: @chipo, email: farai.email_address)
    member = Mukando::Join.call(token: invite.token, user: farai, group_consent: true, ip: "196.27.1.10")
    assert_equal [ Mukando::GROUP_CONSENT_VERSION, Time.current, "196.27.1.10" ], [ member.consent_version, member.consented_at, member.consent_ip ]
    copy = member.consent_copy
    assert_equal "Join Sisters circle", copy["heading"]
    assert_match(/\AChipo invited you to Sisters circle, a savings group kept on Dura\./, copy["body"])
    assert_match(/may store my records in Sisters circle/, copy["checkbox"])
    assert_equal "Agree and join", copy["button"]
    assert_match(/^• Dura never sends group records to AI\. Members can read the group's book/, copy["body"], "rulings 5.9 edit 1")
  end

  test "C-5 / rulings 5.3A: the person who starts a group stores the start id, time and IP; her copy is the start text" do
    travel_to Time.zone.local(2026, 11, 2, 9)
    nyasha = create_user("Nyasha")
    group = Mukando::CreateGroup.call(user: nyasha, name: "Market traders", contribution_day: 5, closed_circle: true, group_consent: true, ip: "196.27.1.11")
    keeper = group.keeper
    assert_equal [ Mukando::GROUP_START_CONSENT_VERSION, Time.current, "196.27.1.11" ], [ keeper.consent_version, keeper.consented_at, keeper.consent_ip ]
    copy = keeper.consent_copy
    assert_equal [ "Start Market traders", "Agree and start the group", "Change the details" ], copy.values_at("heading", "button", "decline")
    assert_match(/\AYou're starting Market traders, a savings group kept on Dura, and you'll be its keeper\./, copy["body"])
    assert_no_match(/invited you/, copy["body"])
    assert_equal Mukando.consent_text(group_name: "Market traders", keeper_name: "x")["checkbox"], copy["checkbox"], "the checkbox is 5.3's, word for word"
    assert_not Mukando::Member.new(keeper.attributes.except("id").merge("consent_version" => "dura-consent-2026-10-29")).valid?
  ensure
    travel_back
  end

  # --- C-6: withdrawal mid-cycle ------------------------------------------------------

  test "C-6: a member can withdraw mid-cycle; afterwards only settling entries can name her" do
    cycle = start!
    cash = location!(@group, @chipo, @chipo, "Chipo — cash")
    rudo_cash = location!(@group, @chipo, @rudo, "Rudo — cash")
    @group.active_members.each { contribute!(@group, @chipo, it.user, 0, it.user == @rudo ? rudo_cash : cash) }
    confirm_everything!(@group)
    loan = Mukando::RecordLoan.call(group: @group, user: @chipo, member_id: mem(@group, @rudo).id, principal_cents: 4_000, location_id: cash.id)
    confirm!(loan.disbursement, @rudo)
    rudo = mem(@group, @rudo)
    error = assert_raises(Mukando::Error) { Mukando::Leave.call(group: @group, user: @rudo) }
    assert_equal "You can leave once this cycle has closed.", error.message

    require "rake"
    Rails.application.load_tasks unless Rake::Task.task_defined?("mukando:withdraw")
    out = capture_io do
      ENV["MEMBER_ID"] = rudo.id.to_s
      Rake::Task["mukando:withdraw"].execute
    ensure
      ENV.delete("MEMBER_ID")
    end.first
    assert_match(/"pseudonymised":false/, out)
    rudo.reload
    assert rudo.withdrawn?
    assert_equal "Rudo", rudo.display_name, "pseudonymised once her cycle closes, not before"
    assert_nil @group.member_for(@rudo), "she can't act in the group any more"

    refused = "Rudo has withdrawn from the group. Only entries that settle this cycle can name her."
    assert_equal refused, assert_raises(Mukando::Error) {
      Mukando::RecordLoan.call(group: @group, user: @chipo, member_id: rudo.id, principal_cents: 100, location_id: cash.id)
    }.message
    assert_equal refused, assert_raises(Mukando::Error) {
      Mukando::AddLocation.call(group: @group, user: @chipo, holder_member_id: rudo.id, kind: "account", label: "Rudo — EcoCash")
    }.message
    assert_raises(Mukando::Error) do
      Mukando::RecordHandover.call(group: @group, user: @chipo, from_location_id: cash.id, to_location_id: rudo_cash.id, amount_cents: 100)
    end
    error = assert_raises(Mukando::Error) { contribute!(@group, @chipo, @rudo, 3, cash) }
    assert_equal "Rudo has withdrawn from the group. Only months already due can be recorded for her.", error.message
    assert_raises(Mukando::Error) { Mukando::AskSwap.call(group: @group, user: @tsitsi, with_member_id: rudo.id) }

    # Settling entries: a missed month, a repayment, moving the money she holds. None asks her to confirm.
    travel_to Time.zone.local(2026, 12, 6, 9)
    missed = Mukando::RecordContribution.call(group: @group, user: @chipo, member_id: rudo.id, month_index: 1, location_id: cash.id)
    repaid = Mukando::RecordRepayment.call(group: @group, user: @chipo, loan_id: loan.id, amount_cents: 4_400, location_id: cash.id)
    moved = Mukando::RecordHandover.call(group: @group, user: @chipo, from_location_id: rudo_cash.id, to_location_id: cash.id, amount_cents: 12_000)
    [ missed, repaid, moved ].each { assert it.confirmed?, it.kind }
    assert_empty Mukando::Confirmation.where(member: rudo, created_at: Time.current)
    assert_pool_adds_up(@group)

    error = assert_raises(Mukando::Error) do
      start_cycle!(@group, @chipo, month: Date.new(2027, 3, 1), order: [ *@group.active_members.pluck(:id), rudo.id ])
    end
    assert_equal "Sisters circle already has a cycle running.", error.message

    # Her payout month, then the share-out: she is pseudonymised when the cycle closes (C-7).
    travel_to Time.zone.local(2027, 2, 5, 9)
    (1..3).each do |i|
      @group.members.select { it.active? }.each { contribute!(@group, @chipo, it.user, i, cash) rescue nil }
      contribute!(@group, @chipo, @rudo, i, cash) rescue nil
    end
    confirm_everything!(@group)
    (0..3).each { Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: it, location_id: cash.id) rescue nil }
    confirm_everything!(@group)
    assert cycle.entries.where(kind: "payout", member: rudo).exists?, "the payout due to her is a settling entry"
    Mukando::FinaliseShareOut.call(group: @group, user: @chipo)
    assert rudo.reload.pseudonymised?
    assert_equal "Former member 3", rudo.display_name
    assert rudo.left_at.present?
    assert_equal "Former member 3 — cash", rudo_cash.reload.label, "C-12 (h): her name goes from the places she held"
    assert_equal "Chipo — cash", cash.reload.label
  end

  test "rulings 5.3A / C-6: a keeper alone in her group who withdraws by privacy@ takes the group and its book with her" do
    nyasha = create_user("Nyasha")
    group = Mukando::CreateGroup.call(user: nyasha, name: "Just me", contribution_day: 5, closed_circle: true, group_consent: true)
    location!(group, nyasha, nyasha, "Nyasha — cash")
    require "rake"
    Rails.application.load_tasks unless Rake::Task.task_defined?("mukando:withdraw")
    out = capture_io do
      ENV["MEMBER_ID"] = group.keeper.id.to_s
      Rake::Task["mukando:withdraw"].execute
    ensure
      ENV.delete("MEMBER_ID")
    end.first
    assert_match(/"group_deleted":true/, out)
    assert_not Mukando::Group.exists?(group.id)
    assert_not Mukando::Location.exists?(group_id: group.id)
  end

  test "C-6: withdrawing core consent (closing the account) withdraws every group consent" do
    start!
    Users::Closure.request!(@tsitsi)
    assert mem_row(@tsitsi).withdrawn?
    error = assert_raises(Users::Closure::OwnerMustTransfer) { Users::Closure.request!(@chipo) }
    assert_instance_of Users::Closure::KeeperMustHandOver, error
    assert_equal "Hand the keeper role of Sisters circle to another member first.", error.message
  end

  def mem_row(user) = Mukando::Member.find_by!(group: @group, user: user)

  # --- M12 / C-7: account closure ----------------------------------------------------

  test "M12 / C-7: closing an account mid-cycle pseudonymises her rows; the book stays whole" do
    start!
    cash = location!(@group, @chipo, @chipo, "Chipo — cash")
    @group.active_members.each { contribute!(@group, @chipo, it.user, 0, cash, note: "Paid at the market") }
    confirm_everything!(@group)
    tsitsi = mem(@group, @tsitsi)
    pool = @group.book.pool_total_cents
    Users::Closure.request!(@tsitsi)
    travel Users::Closure::CLOSE_AFTER + 1.hour do
      assert_equal 1, CloseAccountsJob.perform_now
    end
    assert_not User.exists?(@tsitsi.id)
    tsitsi.reload
    assert_equal [ nil, "Former member 2", true ], [ tsitsi.user_id, tsitsi.display_name, tsitsi.withdrawn? ]
    assert_nil tsitsi.left_at, "still in the running cycle, so her settling entries can be recorded"
    assert_equal pool, @group.book.pool_total_cents
    assert_equal "Former member 2 paid in for month 1", @group.entries.find_by(member: tsitsi).label
    travel_to Time.zone.local(2026, 12, 6, 9)
    settled = Mukando::RecordContribution.call(group: @group, user: @chipo, member_id: tsitsi.id, month_index: 1, location_id: cash.id)
    assert settled.confirmed?
    assert_pool_adds_up(@group)
  end

  test "M12: a closing keeper's role passes on (backstop); a group with nobody else in it is deleted" do
    @chipo.update_columns(closure_requested_at: 30.days.ago, disabled_at: 30.days.ago)
    alone, solo_users = mukando_group!(%w[Farai], name: "Just me")
    Users::Closure.close!(@chipo)
    assert @group.reload.keeper?(@tsitsi), "the longest-standing other member"
    farai = solo_users["Farai"]
    farai.update_columns(closure_requested_at: 30.days.ago, disabled_at: 30.days.ago)
    summary = Users::Closure.close!(farai)
    assert_equal 1, summary[:mukando_groups_deleted]
    assert_not Mukando::Group.exists?(alone.id)
  end

  test "M12: the only user FK in the mukando tables is mukando_members.user_id, SET NULL and guarded" do
    tables = ActiveRecord::Base.connection.tables.grep(/\Amukando_/)
    user_fks = tables.flat_map { |t| ActiveRecord::Base.connection.foreign_keys(t).select { it.to_table == "users" }.map { [ t, it.column, it.on_delete ] } }
    assert_equal [ [ "mukando_members", "user_id", :nullify ] ], user_fks
    member = mem(@group, @rudo)
    assert_raises(ActiveRecord::StatementInvalid) { member.update_columns(user_id: nil) }
  end

  # --- M1 / C-9 / M11 --------------------------------------------------------------------

  test "M1: recording in a group never touches a household's books" do
    household = create_household(user: @chipo, name: "Moyo home")
    start!
    cash = location!(@group, @chipo, @chipo, "Chipo — cash")
    assert_no_difference [ -> { Entry.count }, -> { Posting.count }, -> { Envelope.sum(:balance_cents) }, -> { Loan.count } ] do
      @group.active_members.each { contribute!(@group, @chipo, it.user, 0, cash) }
      confirm_everything!(@group)
      Mukando::RecordPayout.call(group: @group, user: @chipo, month_index: 0, location_id: cash.id)
    end
  end

  test "C-9 / M11: no mukando data in Coach::Context or the weekly digest" do
    give_ai_consent!(@chipo)
    household = create_household(user: @chipo, name: "Moyo home")
    cash_in!(household, { env(household, "Groceries") => 10_000 })
    start!
    secret = location!(@group, @chipo, @chipo, "Chipo — Sisters tin")
    @group.active_members.each { contribute!(@group, @chipo, it.user, 0, secret, note: "Mukando secret note") }
    confirm_everything!(@group)
    Mukando::RecordLoan.call(group: @group, user: @chipo, member_id: mem(@group, @rudo).id, principal_cents: 2_000, location_id: secret.id)
    words = [ "Sisters circle", "Sisters tin", "Mukando secret note", "Tsitsi", "Rudo", "Nyasha", "mukando" ]

    [ Coach::Context.new(household).to_json, Coach::Context.new(household, visible_user_ids: [ @chipo.id ]).to_json ].each do |json|
      words.each { assert_not_includes json.downcase, it.downcase }
    end
    monday = Date.new(2026, 11, 9)
    travel_to Time.utc(2026, 11, 9, 5, 30) do
      mail = DigestsMailer.weekly(@chipo, household, monday)
      assert_equal [ @chipo.email_address ], mail.to
      [ mail.html_part.decoded, mail.text_part.decoded ].each do |body|
        words.each { assert_not_includes body.downcase, it.downcase }
      end
    end
  end
end
