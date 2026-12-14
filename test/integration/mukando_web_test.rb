require "test_helper"

# Mukando on the web (tmp/BRIEF.md S2: M9, M13, M14; Legal C-2, C-4, C-5,
# rulings 5.3/5.5/5.6/5.7): starting a group, inviting and joining (a
# brand-new Dura user with no household too), the members list, starting a
# cycle, the Record sheet, confirming and disputing, the in-app notices, the
# footer on every screen and the entry points.
class MukandoWebTest < ActionDispatch::IntegrationTest
  FOOTER = "Dura only keeps your group's records. Your money stays with your members: Dura never holds or moves it."
  T4 = "This group is only for people I invite. Members pay in their own money, and only members borrow from it. " \
    "I won't use it to collect money from, or lend to, the public."
  T5 = "I've read the note about this charge. It is our group's own rule, not Dura's."

  setup do
    travel_to Time.zone.local(2026, 11, 10, 12)
    @group, @u = mukando_group!(%w[Chipo Tsitsi Rudo])
    @chipo, @tsitsi, @rudo = @u.values_at("Chipo", "Tsitsi", "Rudo")
  end

  teardown { travel_back }

  def assert_footer
    assert_select "#mukando-footer", text: /#{Regexp.escape(FOOTER)}/
    assert_select "#mukando-footer a[href=?]", "/terms#section-4-money-records-only", text: "Terms"
  end

  def started!(charge_bps: 0)
    start_cycle!(@group, @chipo, month: Date.new(2026, 11, 1), charge_bps: charge_bps,
      order: [ mem(@group, @tsitsi), mem(@group, @chipo), mem(@group, @rudo) ].map(&:id))
  end

  # --- Starting a group (R18, T-4, M9) -----------------------------------------

  test "starting a group: details with the T-4 tick, then the group agreement; no household needed" do
    nyasha = create_user("Nyasha")
    sign_in_as nyasha
    assert nyasha.memberships.none?

    get new_mukando_group_path
    assert_response :success
    assert_select "label.tick", text: T4
    assert_footer

    post mukando_groups_path, params: { group: { name: "Book club savers", contribution_day: "5", currency: "USD" } }
    assert_response :unprocessable_entity
    assert_select ".err", text: "Tick the box to confirm the group is only for people you invite."

    details = { name: "Book club savers", contribution_day: "5", currency: "ZAR", closed_circle: "1" }
    assert_no_difference "Mukando::Group.count" do
      post mukando_groups_path, params: { group: details }
    end
    assert_response :success
    text = Mukando.consent_text(group_name: "Book club savers", keeper_name: "Nyasha", version: Mukando::GROUP_START_CONSENT_VERSION)
    assert_select "h1", "Start Book club savers"
    assert_select "label.tick", text: text["checkbox"]
    assert_select "#mukando-agree li", text: /\AAs keeper, you record entries for the group\./
    assert_select "#mukando-agree li", text: /\ADura never sends group records to AI\./
    assert_select "#mukando-agree p", text: /\AYou're starting Book club savers/
    assert_select "#mukando-agree a", "Change the details"
    assert_select "input[type=submit][value=?]", "Agree and start the group"
    assert_not_includes response.body, "invited you"
    assert_footer

    post mukando_groups_path, params: { group: details, confirming: "1" }
    assert_response :unprocessable_entity
    assert_select ".err", text: "Tick the box to agree to what members of the group will see."

    post mukando_groups_path, params: { group: details, confirming: "1", group_consent: "1" }
    group = Mukando::Group.find_by!(name: "Book club savers")
    assert_redirected_to mukando_group_path(group)
    assert_equal [ "ZAR", "R", 5 ], [ group.currency_code, group.currency_symbol, group.contribution_day ]
    assert_equal Consent::TERMS_VERSION, group.closed_circle_version
    assert_equal nyasha.id, group.keeper.user_id
    assert_equal Mukando::GROUP_START_CONSENT_VERSION, group.keeper.consent_version
    assert nyasha.reload.memberships.none?, "no household is made"

    follow_redirect!
    assert_select "h1", "Book club savers"
    assert_select "#mk-start", text: /needs at least 2 members/
    assert_footer
  end

  # --- Inviting and joining (M9, C-4, C-5, rulings 5.3 and 5.6) -----------------

  test "a brand-new Dura user joins from the emailed link: name, core consent, group agreement; no household" do
    sign_in_as @chipo
    assert_enqueued_emails 1 do
      post mukando_group_invites_path(@group), params: { email: "Nyasha@Example.com" }
    end
    assert_redirected_to mukando_group_members_path(@group)
    invite = @group.invites.sole
    assert_equal "nyasha@example.com", invite.email

    mail = MukandoMailer.invite(invite)
    assert_equal "Chipo invited you to Sisters circle on Dura", mail.subject
    text = mail.text_part.body.to_s
    assert_includes text, "Chipo invited you to join Sisters circle, a savings group (mukando) kept on Dura."
    assert_includes text, "It never holds or moves money. The money stays with the members."
    assert_includes text, "The link works for 30 days. If you don't join, we delete this invitation and your email address."
    assert_includes text, "/mukando/join/#{invite.token}"
    assert_includes mail.html_part.body.to_s, "never your email address"
    sign_out

    get mukando_join_path(invite.token)
    assert_response :success
    assert_select "h1", "Chipo invited you to Sisters circle"
    assert_select "#first_name"
    assert_footer

    post mukando_join_continue_path(invite.token), params: { first_name: "Nyasha" }
    nyasha = User.find_by!(email_address: "nyasha@example.com")
    assert_redirected_to consent_path
    assert_not nyasha.core_consent?

    post consent_path, params: { core: "1" }
    assert_redirected_to mukando_join_path(invite.token)
    follow_redirect!
    words = Mukando.consent_text(group_name: "Sisters circle", keeper_name: "Chipo")
    assert_select "h1", words["heading"]
    assert_select "label.tick", text: words["checkbox"]
    assert_select "input#group_consent:not([checked])"
    assert_select "input[type=submit][value=?][disabled]", words["button"]

    post mukando_join_path(invite.token)
    assert_response :unprocessable_entity
    assert_select ".err", text: "Tick the box to agree to what members of the group will see."

    post mukando_join_path(invite.token), params: { group_consent: "1" }, env: { "REMOTE_ADDR" => "196.27.1.9" }
    assert_redirected_to mukando_group_path(@group)
    member = @group.members.find_by!(user: nyasha)
    assert_equal [ Mukando::GROUP_CONSENT_VERSION, "196.27.1.9" ], [ member.consent_version, member.consent_ip ]
    assert_not Mukando::Invite.exists?(invite.id), "C-4: accepting deletes the invite"
    assert nyasha.reload.memberships.none?, "no household is made"

    follow_redirect!
    assert_select "h1", "Sisters circle"
    assert_footer

    # Without a table, the household page offers her groups.
    get new_household_path
    assert_select "#my-mukando[href=?]", mukando_root_path
  end

  test "an existing Dura user signs in from the link; Not now deletes the invite; an old link has gone" do
    nyasha = create_user("Nyasha")
    invite = Mukando::InviteMember.call(group: @group, user: @chipo, email: nyasha.email_address)

    get mukando_join_path(invite.token)
    assert_select "#first_name", false
    post mukando_join_continue_path(invite.token)
    assert_redirected_to mukando_join_path(invite.token)
    follow_redirect!
    assert_select "#mk-join-decline"

    delete mukando_join_path(invite.token)
    assert_response :success
    assert_select "h1", "No problem"
    assert_not Mukando::Invite.exists?(invite.id), "C-4: declining deletes the invite"
    assert_footer

    get mukando_join_path(invite.token)
    assert_response :not_found
    assert_select "h1", "This invite has gone"
  end

  test "members see first names only; the keeper sees waiting invites and can cancel them" do
    invite = Mukando::InviteMember.call(group: @group, user: @chipo, email: "nyasha@example.com")

    sign_in_as @tsitsi
    get mukando_group_members_path(@group)
    assert_select ".member", text: /Chipo/
    assert_no_match "nyasha@example.com", response.body
    assert_no_match @chipo.email_address, response.body
    assert_select "#mk-invite", false
    assert_footer
    post mukando_group_invites_path(@group), params: { email: "x@example.com" }
    assert_response :not_found

    sign_in_as @chipo
    get mukando_group_members_path(@group)
    assert_select "#mk-invites", text: /nyasha@example.com/
    assert_no_match @tsitsi.email_address, response.body
    delete mukando_group_invite_path(@group, invite)
    assert_redirected_to mukando_group_members_path(@group)
    assert_not Mukando::Invite.exists?(invite.id)
  end

  test "a group is only reachable by its own members" do
    outsider = create_user("Nyasha")
    sign_in_as outsider
    get mukando_group_path(@group)
    assert_response :not_found
    get mukando_group_record_path(@group)
    assert_response :not_found

    sign_in_as @tsitsi
    get mukando_group_record_path(@group)
    assert_response :not_found, "only the keeper records (K2)"
  end

  # --- Starting a cycle (R20, M5–M7, C-2, rulings 5.5/5.7) ---------------------

  test "rules in plain words, the P2 note and the T-5 tick for a charge, then the cycle starts" do
    sign_in_as @chipo
    get new_mukando_group_cycle_path(@group)
    assert_response :success
    assert_select "#cycle_loan_charge[value]", false, "L-5: never pre-filled"
    assert_footer

    ids = [ @tsitsi, @chipo, @rudo ].map { mem(@group, it).id }
    rules = { round_amount: "100", savings_amount: "20", loan_charge: "10", month: "2026-11-01",
              order: { ids[0] => "1", ids[1] => "2", ids[2] => "3" } }

    post preview_mukando_group_cycle_path(@group), params: { cycle: rules.merge(order: { ids[0] => "1", ids[1] => "1", ids[2] => "3" }) }
    assert_response :unprocessable_entity
    assert_select ".err", text: "Give each member a different month."

    post preview_mukando_group_cycle_path(@group), params: { cycle: rules }
    assert_response :success
    assert_select "#mk-rules-plain li", text: "Loans from the pool: 10% of the amount borrowed, charged once, repaid by the end of the cycle."
    assert_select "#mk-rules-plain li", text: /every member pays \$120\.00: \$100\.00 to that month's recipient and \$20\.00 into the savings pool/
    assert_select ".mk-order li", text: /Tsitsi · 5 Nov 2026/
    assert_select "#mk-charge-note[role=note]", text: /\AA 10% charge works out to about 59% a year for a loan taken at the start of the cycle, and more for loans taken later\. Zimbabwe's law limits interest on any loan, including in a savings group, to 5% a year at present\./
    assert_select "label.tick", text: T5
    assert_nil @group.reload.open_cycle, "the preview saves nothing"

    post mukando_group_cycle_path(@group), params: { cycle: rules }
    assert_response :unprocessable_entity
    assert_select ".err", text: "Tick the box to confirm you've read the note about the loan charge."

    post mukando_group_cycle_path(@group), params: { cycle: rules, loan_charge_acknowledged: "1" }
    assert_redirected_to mukando_group_path(@group)
    cycle = @group.reload.open_cycle
    assert_equal [ 10_000, 2_000, 1_000, Date.new(2026, 11, 5), 3 ], [ cycle.round_cents, cycle.savings_cents, cycle.loan_charge_bps, cycle.starts_on, cycle.months ]
    assert_equal ids, cycle.turns.map(&:member_id)
    assert_equal Mukando::LOAN_CHARGE_ACK_VERSION, cycle.loan_charge_acknowledged_version
  end

  test "no charge: no P2 note and no T-5 tick" do
    sign_in_as @chipo
    ids = @group.active_members.pluck(:id)
    post preview_mukando_group_cycle_path(@group), params: { cycle: { round_amount: "50", month: "2026-12-01", order: ids.each_with_index.to_h { |id, i| [ id, i + 1 ] } } }
    assert_response :success
    assert_select "#mk-charge-note", false
    assert_select "label.tick", false
    assert_select "#mk-rules-plain li", text: "There is no savings pool, so no loans this cycle."
  end

  # --- F3 on the web: record, confirm, dispute, reverse, pay out ---------------

  test "a month: the keeper records, members confirm or dispute, the keeper reverses and pays out" do
    cycle = started!
    cash = location!(@group, @chipo, @chipo, "Chipo cash")

    sign_in_as @chipo
    get mukando_group_record_path(@group)
    assert_select ".mk-choice", text: /Someone paid in/
    assert_footer
    get mukando_group_record_path(@group, kind: "contribution")
    assert_select "#record_round_amount[value=?]", "100"

    post mukando_group_record_path(@group), params: { kind: "location", record: { holder_member_id: mem(@group, @tsitsi).id,
      location_kind: "account", label: "Tsitsi 0772 123 456" } }
    assert_response :unprocessable_entity
    assert_select ".err", text: /Don't enter full account, card or phone numbers/

    %w[Tsitsi Rudo].each do |name|
      post mukando_group_record_path(@group), params: { kind: "contribution", record: { member_id: mem(@group, @u[name]).id,
        month_index: "0", location_id: cash.id, round_amount: "100", savings_amount: "20" } }
      assert_redirected_to mukando_group_path(@group)
    end
    assert_equal "Recorded $120.00 from Rudo. It counts once Rudo confirms it.", flash[:notice]
    post mukando_group_record_path(@group), params: { kind: "contribution", record: { member_id: mem(@group, @chipo).id,
      month_index: "0", location_id: cash.id, round_amount: "100", savings_amount: "20" } }
    follow_redirect!
    assert_select "#mk-this-month .stat", text: /Pot so far \(confirmed\)\s*\$100\.00/
    assert_select "#mk-this-month li.missing", text: /Tsitsi.*\$120\.00 waiting for confirmation/
    assert_select "#mk-pool .kv", text: /Chipo cash.*\$120\.00.*\+\$240\.00 waiting/m
    assert_select "#mk-book .mk-pill", text: "Waiting for confirmation", count: 2

    tsitsi_entry = cycle.entries.find_by!(member: mem(@group, @tsitsi))
    rudo_entry = cycle.entries.find_by!(member: mem(@group, @rudo))

    # Tsitsi: the table notice, the inbox, confirm.
    sign_in_as @tsitsi
    get mukando_confirmations_path
    assert_select ".mk-confirm", count: 1, text: /Tsitsi paid in for month 1/
    assert_footer
    patch mukando_confirmation_path(tsitsi_entry.confirmations.find_by!(member: mem(@group, @tsitsi))), params: { decision: "confirm" }
    assert_equal "confirmed", tsitsi_entry.reload.status
    get mukando_group_path(@group)
    assert_select "#mk-position .kv", text: /I've paid in \(confirmed\)\s*\$120\.00/
    assert_select "#mk-position .kv", text: /My payout month\s*Month 1 \(5 Nov 2026\)/

    # Rudo disputes, which needs a note; the keeper sees it and reverses.
    sign_in_as @rudo
    rudo_c = rudo_entry.confirmations.find_by!(member: mem(@group, @rudo))
    patch mukando_confirmation_path(rudo_c), params: { decision: "dispute" }
    assert_equal "Say what's wrong, so the keeper can put it right.", flash[:alert]
    patch mukando_confirmation_path(rudo_c), params: { decision: "dispute", note: "I paid $100.00 only" }
    assert_equal "disputed", rudo_entry.reload.status

    sign_in_as @chipo
    get mukando_root_path
    assert_select "#mukando-notice", text: /1 entry was disputed/
    get mukando_group_path(@group)
    assert_select "#mk-flagged .mk-said", text: "Rudo said: “I paid $100.00 only”"
    post reverse_mukando_group_entry_path(@group, rudo_entry), params: { note: "Recorded the wrong amount" }
    assert_equal "reversed", rudo_entry.reload.status
    post mukando_group_record_path(@group), params: { kind: "contribution", record: { member_id: mem(@group, @rudo).id,
      month_index: "0", location_id: cash.id, round_amount: "100", savings_amount: "0" } }
    assert_redirected_to mukando_group_path(@group)

    # Payout: only confirmed round money ($200.00: Chipo's and Tsitsi's).
    post mukando_group_record_path(@group), params: { kind: "payout", record: { month_index: "0", location_id: cash.id, amount: "300" } }
    assert_response :unprocessable_entity
    assert_select ".err", text: "Month 1's pot has $200.00 confirmed and not yet paid out."
    post mukando_group_record_path(@group), params: { kind: "payout", record: { month_index: "0", location_id: cash.id } }
    assert_equal "Recorded the $200.00 payout to Tsitsi. It counts once Tsitsi confirms it.", flash[:notice]
    payout = cycle.entries.find_by!(kind: "payout")

    sign_in_as @tsitsi
    get mukando_group_path(@group)
    assert_select "#mk-waiting .mk-confirm", text: /Payout to Tsitsi for month 1/
    patch mukando_confirmation_path(payout.confirmations.sole), params: { decision: "confirm" }
    assert_equal "confirmed", payout.reload.status
    assert_pool_adds_up(@group)
  end

  # --- Entry points, notices, closure -------------------------------------------

  test "Mukando from the table and Settings; the table shows what waits for me" do
    started!
    cash = location!(@group, @chipo, @chipo, "Chipo cash")
    contribute!(@group, @chipo, @tsitsi, 0, cash)
    household = create_household(user: @tsitsi, name: "Moyo family")

    sign_in_with_household(@tsitsi, household)
    get root_path
    assert_select "#rail-mukando[href=?]", mukando_root_path
    assert_select "#mukando-notice", text: /1 entry waits for you to confirm\.\s*Sisters circle/
    get mukando_root_path
    assert_select ".mk-group-link", text: /Sisters circle\s*Chipo keeps the book/
    assert_footer
  end

  test "account closure lists the groups a keeper must hand over first" do
    sign_in_as @chipo
    get account_closure_path
    assert_select "#close-keeper", text: /You keep the book of Sisters circle/
    assert_select "#close-keeper a[href=?]", mukando_group_path(@group)
    assert_select "#close-confirm", false
  end

  test "the group overview: whose turn, who has paid in, one primary action, the rest in a menu" do
    started!
    cash = location!(@group, @chipo, @chipo, "Chipo cash")
    confirm!(contribute!(@group, @chipo, @rudo, 0, cash, round_cents: 10_000, savings_cents: 2_000), @rudo)
    sign_in_as @chipo
    get mukando_group_path(@group)
    assert_select "a#mk-record.btn.pri", 1
    assert_select "#mk-this-month .mk-turn", /Pot goes to\s*Tsitsi/
    assert_select "#mk-paid-count", "1 of 3"
    assert_select "#mk-this-month .meter[aria-label=?]", "1 of 3 members have paid in"
    assert_select "#mk-this-month li.is-turn", /Tsitsi\s*gets the pot/
    assert_select "#mk-menu .more-pop" do
      assert_select "a#mk-keeper-link", "Hand over the book"
      assert_select "a#mk-membership-link"
      assert_select "a[href=?]", mukando_group_members_path(@group), text: "Members & invites"
    end
    assert_select "#mk-more", 0

    sign_in_as @tsitsi
    get mukando_group_path(@group)
    assert_select "a#mk-record", 0, "only the keeper records"
  end
end
