require "test_helper"
require "rake"

# Legal E-6: account closure. Settings > "Close my account" and withdrawing the
# core agreement are the same request; CloseAccountsJob closes the account
# within 30 days: households where they are alone and the pocket deleted,
# shared records kept under a first-name stand-in, everything else gone.
class AccountClosureTest < ActionDispatch::IntegrationTest
  setup do
    Rails.cache.clear
    @household = create_household(name: "Moyo family")
    @rudo = owner_of(@household)
    @tendai = create_user("Tendai", email: "tendai.closing@example.test")
    @household.memberships.create!(user: @tendai, role: "member")
    @groceries = env(@household, "Groceries")
    @transport = env(@household, "Transport")
  end

  # --- The Settings flow ---------------------------------------------------------

  test "Settings links to Close my account; the page offers the export first, then one tick" do
    sign_in_with_household(@tendai, @household)
    get settings_path
    assert_select "a#open-close-account[href=?]", account_closure_path

    get account_closure_path
    assert_response :success
    assert_select "#close-export .export-row", text: /Moyo family/
    assert_select "#close-export a[href=?]", export_path(format: :csv, household_id: @household.id)
    assert_select "#close-confirm input[type=checkbox][name=confirm]:not([checked])"
    assert_select "#close-confirm input#close-account[disabled]"
    assert_select "#close-blockers", 0

    post account_closure_path
    assert_redirected_to account_closure_path
    assert_nil @tendai.reload.closure_requested_at
  end

  test "closing from Settings ends exactly like withdrawing: signed out, disabled, consent withdrawn, marked for closure" do
    give_ai_consent!(@tendai)
    token = Session.issue_token!(user: @tendai, name: "cli", request: nil).token
    sign_in_with_household(@tendai, @household)

    freeze_time do
      post account_closure_path, params: { confirm: "1" }
      assert_redirected_to new_session_path
      @tendai.reload
      assert_equal Time.current, @tendai.disabled_at
      assert_equal Time.current, @tendai.closure_requested_at
    end
    assert_equal 0, @tendai.sessions.count
    assert_equal %w[ai core], @tendai.consents.order(:id).last(2).map(&:kind)
    assert @tendai.consents.order(:id).last(2).all?(&:withdrawal?)
    get api_v1_me_path, headers: { "Authorization" => "Bearer #{token}" }
    assert_response :unauthorized
  end

  test "asking to close unlinks Muchiround Visa at once, from Close my account and from withdrawing" do
    linked = ->(user) { user.update_columns(visa_sub: "sub-#{user.id}", visa_linked_at: 1.day.ago, visa_link_notice_version: Visa::LINK_NOTICE_VERSION) }
    linked.(@tendai)
    sign_in_with_household(@tendai, @household)
    get account_closure_path
    assert_select "#close-what li", text: /Your Muchiround Visa is unlinked now/

    post account_closure_path, params: { confirm: "1" }
    @tendai.reload
    assert_nil @tendai.visa_sub
    assert_nil @tendai.visa_linked_at
    assert_nil @tendai.visa_link_notice_version
    assert @tendai.closure_requested_at, "still waiting for the closure job: only the link goes now"
    assert User.exists?(@tendai.id)

    farai = create_user("Farai")
    @household.memberships.create!(user: farai, role: "member")
    linked.(farai)
    sign_in_with_household(farai, @household)
    delete consent_path
    assert_redirected_to new_session_path
    assert_nil farai.reload.visa_sub
    assert_nil farai.visa_link_notice_version
  end

  test "the close page says nothing about Visa when none is linked" do
    sign_in_with_household(@tendai, @household)
    get account_closure_path
    assert_select "#close-what li", text: /Visa/, count: 0
  end

  test "an owner can't close or withdraw while a shared household still needs them" do
    sign_in_with_household(@rudo, @household)
    get account_closure_path
    assert_select "#close-blockers", text: /Moyo family/
    assert_select "#close-confirm", 0

    post account_closure_path, params: { confirm: "1" }
    assert_redirected_to account_closure_path
    assert_match "Make another member the owner of Moyo family first", flash[:alert]
    assert_nil @rudo.reload.closure_requested_at
    assert_nil @rudo.disabled_at

    get agreement_path
    assert_select "#withdraw-blockers", text: /Moyo family/
    delete consent_path
    assert_redirected_to agreement_path
    assert_nil @rudo.reload.closure_requested_at
    assert Consent.active?(@rudo, :core)

    assert_raises(Users::Closure::OwnerMustTransfer) { Users::Closure.request!(@rudo) }

    # After handing over, the same request goes through.
    post switch_household_path(@household, to: "members")
    assert_redirected_to memberships_path
    post transfer_membership_path(@household.memberships.find_by!(user: @tendai))
    post account_closure_path, params: { confirm: "1" }
    assert_redirected_to new_session_path
    assert @rudo.reload.closure_requested_at
  end

  test "the owner block is stated at the top, with no confirm wording and the right number" do
    sign_in_with_household(@rudo, @household)
    get account_closure_path
    assert_select "#close-blocked", text: /You can't close your account until you hand over Moyo family\./
    assert_select "#close-blocked", text: /that household, and it has other members/
    assert_select "#close-blockers h2", "3. Hand over your household"
    assert_select "#close-blockers .note", text: /this household.*it will be deleted/
    assert_no_match(/confirm below/, response.body)
    assert_select "a[href=?]", "mailto:privacy@muchiround.com", text: "privacy@muchiround.com"

    second = create_household(user: @rudo, name: "Banda house")
    second.memberships.create!(user: create_user("Chipo"), role: "member")
    get account_closure_path
    assert_select "#close-blocked", text: /until you hand over Moyo family and Banda house\./
    assert_select "#close-blocked", text: /those households, and they have other members/
    assert_select "#close-blockers h2", "3. Hand over your households"
    assert_select "#close-blockers .note", text: /these households.*they will be deleted/
  end

  test "without a block there is no block notice and the page points at the confirm below" do
    sign_in_with_household(@tendai, @household)
    get account_closure_path
    assert_select "#close-blocked", 0
    assert_select "#close-export .note", text: /Once you confirm below/
  end

  test "export buttons name the household and format, on the close page and the withdraw section" do
    sign_in_with_household(@tendai, @household)
    Users::Pocket.find_or_create_for(@tendai, like: @household)
    [ account_closure_path, agreement_path ].each do |path|
      get path
      assert_select "a[href=?][aria-label=?]", export_path(format: :csv, household_id: @household.id), "Download Moyo family as CSV"
      assert_select "a[href=?][aria-label=?]", export_path(format: :json, household_id: @household.id), "Download Moyo family as JSON"
      assert_select "a[aria-label=?]", "Download Private pocket as CSV"
      assert_select "a[aria-label=?]", "Download Private pocket as JSON"
    end
  end

  test "a household where they are the only member is listed as deleted, not as a blocker" do
    solo = create_household(user: @tendai, name: "Tendai side hustle")
    sign_in_with_household(@tendai, @household)
    get account_closure_path
    assert_select "#close-what li", text: /Tendai side hustle.*only member/
    assert_select "#close-blockers", 0
    assert_equal [ solo ], Users::Closure.sole_member_households(@tendai)
  end

  # --- The closure job -----------------------------------------------------------

  test "after closure the email exists nowhere, the shared books still balance and keep the first name" do
    email = @tendai.email_address
    cash_in!(@household, { @groceries => 20_000, @transport => 5_000 }, user: @rudo)
    spend = spend!(@household, @groceries, 3_000, user: @tendai, note: "Bread and milk")
    Ledger::ReconcileCount.call(household: @household, user: @tendai, envelope_id: @transport.id, counted_cents: 4_800,
      reason: CashCount::REASONS.keys.first)
    # Allowances both ways: Tendai pays Rudo (records in the household and in
    # Rudo's pocket), Rudo pays Tendai (creates Tendai's pocket).
    Ledger::PayAllowance.call(household: @household, user: @tendai, recipient_id: @rudo.id, amount_cents: 1_000, cash_envelope_id: @groceries.id)
    Ledger::PayAllowance.call(household: @household, user: @rudo, recipient_id: @tendai.id, amount_cents: 500, cash_envelope_id: @groceries.id)
    tendai_pocket = @tendai.reload.pocket
    scan = @household.receipt_scans.create!(user: @tendai, source: "email", status: "ready",
      email_text: "From: Tendai <#{email.upcase}>\nOK Mart: bread 1.20")
    # A debt Tendai added and paid on: both user references re-point on closure.
    debt = Debts::Add.call(household: @household, user: @tendai,
      attributes: { name: "Tendai card", balance: "100", rate: "12", minimum_payment: "10" })
    Debts::Pay.call(debt: debt, user: @tendai, amount_cents: 1_000)
    # A household Tendai left earlier still holds an entry Tendai made.
    left = create_household(user: create_user("Chipo"), name: "Old flat")
    left.memberships.create!(user: @tendai, role: "member")
    cash_in!(left, { env(left, "Groceries") => 1_000 }, user: @tendai)
    left.memberships.find_by!(user: @tendai).destroy!
    # Alone in this one: it goes with the account.
    solo = create_household(user: @tendai, name: "Tendai side hustle")
    cash_in!(solo, { env(solo, "Groceries") => 700 }, user: @tendai)
    # Invitations sent by Tendai, and one addressed to Tendai.
    @household.invitations.create!(email: "friend@example.test", invited_by: @tendai)
    left.invitations.create!(email: email, invited_by: owner_of(left))
    Session.issue_token!(user: @tendai, name: "cli", request: nil)
    @tendai.sessions.create!

    Users::Closure.request!(@tendai, ip: "203.0.113.9", user_agent: "Phone/1")
    consents_before = Consent.where(user_id: @tendai.id).count

    travel Users::Closure::CLOSE_AFTER + 1.hour do
      assert_equal 1, CloseAccountsJob.perform_now
    end

    assert_not User.exists?(@tendai.id)
    assert_not Household.exists?(solo.id)
    assert_not Household.exists?(tendai_pocket.id)
    assert_equal 0, Session.where(user_id: @tendai.id).count
    assert_equal 0, Membership.where(user_id: @tendai.id).count
    assert_equal 0, Invitation.where(invited_by_id: @tendai.id).count
    assert_email_nowhere email

    # Shared books: same entries, same balances, under a first-name stand-in.
    stand_in = spend.reload.created_by
    assert stand_in.former_member?
    assert_equal @household.id, stand_in.former_member_of_id
    assert_equal "Tendai", stand_in.display_name
    assert stand_in.disabled?
    assert_not stand_in.reachable_by_email?
    assert_equal stand_in, @household.cash_counts.sole.counted_by
    assert_equal stand_in, scan.reload.user
    assert_includes scan.email_text, "[address removed]"
    assert_equal stand_in, debt.reload.created_by
    assert_equal [ stand_in ], debt.events.map(&:actor).uniq
    assert_equal [ stand_in.id ], AllowanceTransfer.where(household: @household).where.not(created_by_id: @rudo.id).pluck(:created_by_id)
    assert_not_includes @household.reload.users.map(&:id), stand_in.id
    other = left.entries.sole.created_by
    assert other.former_member?
    assert_not_equal stand_in, other, "one stand-in per household, so nothing links them"
    assert_ledger_consistent(@household)
    assert_ledger_consistent(left)
    assert_ledger_consistent(@rudo.reload.pocket)
    assert_empty LedgerVerifyJob.perform_now
    assert_empty Posting.group(:entry_id).having("SUM(amount_cents) <> 0").count

    # The household and Rudo carry on.
    assert @household.owner?(@rudo)
    assert_equal [ @rudo.id ], @household.memberships.pluck(:user_id)
    # Agreement records stay (Privacy Notice section 8).
    assert_equal consents_before, Consent.where(user_id: @tendai.id).count
    assert consents_before.positive?
  end

  test "nothing closes before it is due, and a second run finds nothing" do
    Users::Closure.request!(@tendai)
    travel Users::Closure::CLOSE_AFTER - 1.hour do
      assert_equal 0, CloseAccountsJob.perform_now
    end
    assert User.exists?(@tendai.id)
    travel Users::Closure::CLOSE_AFTER + 1.minute do
      assert_equal 1, CloseAccountsJob.perform_now
      assert_equal 0, CloseAccountsJob.perform_now
    end
    assert_not User.exists?(@tendai.id)
  end

  test "an owner whose request came another way hands over to the longest-standing member, so the closure never stalls" do
    newer = create_user("Farai")
    @household.memberships.create!(user: newer, role: "member")
    Consents::Withdraw.call(user: @rudo, kind: :core) # e.g. an email request
    travel Users::Closure::CLOSE_AFTER + 1.hour do
      CloseAccountsJob.perform_now
    end
    assert_not User.exists?(@rudo.id)
    assert @household.reload.owner?(@tendai)
    assert_not @household.owner?(newer)
  end

  test "deleting the household later deletes the stand-in with it" do
    cash_in!(@household, { @groceries => 2_000 }, user: @tendai)
    Users::Closure.request!(@tendai)
    Users::Closure.close!(@tendai.reload)
    stand_in = User.where(former_member_of_id: @household.id).sole
    Households::DestroyJob.perform_now(@household.id)
    assert_not User.exists?(stand_in.id)
  end

  test "stand-ins can't sign in and are never mailed" do
    cash_in!(@household, { @groceries => 2_000 }, user: @tendai)
    Users::Closure.request!(@tendai)
    Users::Closure.close!(@tendai.reload)
    stand_in = User.where(former_member_of_id: @household.id).sole
    assert_not_includes User.enabled, stand_in
    assert_not_includes AnnouncementsMailer.recipients, stand_in
    assert_not_includes Users::Closure.pending, stand_in
    assert_raises(ArgumentError) { Users::Closure.close!(stand_in) }
  end

  test "agreement records of a closed account are deleted 3 years after the last one" do
    Users::Closure.request!(@tendai)
    Users::Closure.close!(@tendai.reload)
    assert Consent.where(user_id: @tendai.id).exists?
    travel Users::Closure::CONSENT_RETENTION - 1.day do
      CloseAccountsJob.perform_now
    end
    assert Consent.where(user_id: @tendai.id).exists?
    travel Users::Closure::CONSENT_RETENTION + 1.day do
      CloseAccountsJob.perform_now
    end
    assert_not Consent.where(user_id: @tendai.id).exists?
    assert Consent.where(user_id: @rudo.id).exists?
  end

  # --- The rake task -------------------------------------------------------------

  test "rake accounts:closures lists pending closures as a dry run; APPLY=1 closes the due ones" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("accounts:closures")
    task = Rake::Task["accounts:closures"]
    solo = create_household(user: @tendai, name: "Tendai side hustle")
    farai = create_user("Farai")
    Users::Closure.request!(@tendai)
    travel_to 1.day.from_now do
      Users::Closure.request!(farai)
    end

    travel Users::Closure::CLOSE_AFTER + 1.hour do
      out, = capture_io { task.reenable; task.invoke }
      assert_match "DRY RUN: 2 account(s) waiting to be closed, 1 due now", out
      assert_match(/user #{@tendai.id} .*DUE .*delete households \[#{solo.id}\].*leave households \[#{@household.id}\]/, out)
      assert_match(/user #{farai.id} .*closes /, out)
      assert_no_match(/tendai|farai|@/i, out.gsub(/user \d+/, ""))
      assert User.exists?(@tendai.id)

      ENV["APPLY"] = "1"
      out, = capture_io { task.reenable; task.invoke }
      assert_match "closed 1 account(s), 1 still waiting", out
    ensure
      ENV.delete("APPLY")
    end
    assert_not User.exists?(@tendai.id)
    assert User.exists?(farai.id)
  end

  # --- Settings > Your agreement cosmetics (Nick's review) -----------------------

  test "the household AI explanation is body text on its own line" do
    sign_in_with_household(@tendai, @household)
    get agreement_path
    assert_select "#agreement-ai p.ai-explain:not(.note)", text: /Any one member's yes/
    css = Rails.root.join("app/assets/stylesheets/application.css").read
    assert_match(/\.ai-status \.d\{display:block;[^}]*font-size:1rem/, css)
    assert_match(/#consent \.btn:disabled,[^{]*\{opacity:1;background:transparent;border-color:var\(--line\)/, css)
  end

  private
    # Every text-like column of every table, plus the decrypted receipt text.
    def assert_email_nowhere(email)
      conn = ActiveRecord::Base.connection
      (conn.tables - %w[schema_migrations ar_internal_metadata]).each do |table|
        conn.columns(table).select { |c| %i[string text json jsonb].include?(c.type) }.each do |column|
          count = conn.select_value("SELECT COUNT(*) FROM #{conn.quote_table_name(table)} " \
            "WHERE #{conn.quote_column_name(column.name)}::text ILIKE #{conn.quote("%#{email}%")}")
          assert_equal 0, count.to_i, "#{email} is still in #{table}.#{column.name}"
        end
      end
      ReceiptScan.where.not(email_text: nil).find_each do |scan|
        assert_not_includes scan.email_text.downcase, email.downcase
      end
    end
end
