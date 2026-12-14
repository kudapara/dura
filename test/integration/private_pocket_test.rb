require "test_helper"

# Private pockets: a solo book per user, isolated by the same tenancy as any
# household. The partner sees "Allowance → Kuda $X" leave the household and
# nothing else: not the pocket, its balance, its entries or that it exists.
class PrivatePocketTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(name: "Kuda & family")
    @kuda = owner_of(@household)
    @rudo = create_user("Rudo")
    @household.memberships.create!(user: @rudo, role: "member")
    @fun = env(@household, "Transport")
    cash_in!(@household, { @fun => 5_000 })
  end

  def pay_kuda!(amount = 2_500)
    Ledger::PayAllowance.call(household: @household, user: @rudo, recipient_id: @kuda.id, amount_cents: amount,
      cash_envelope_id: @fun.id)
  end

  def pocket = @kuda.reload.pocket

  # --- Opening it -------------------------------------------------------------

  test "Private in settings opens (and on first visit creates) the pocket" do
    sign_in_with_household(@kuda, @household)
    get settings_section_path("household")
    assert_select "a#open-pocket[href=?]", pocket_path

    get pocket_path
    assert_redirected_to root_path
    assert pocket.pocket?
    follow_redirect!
    assert_select ".hh.pocket-mark", text: /Private pocket/
    assert_select ".pocket-bar", text: /Only you can see this book/
    assert_select ".pocket-bar button", text: "Back to Kuda & family"
    assert_select "#household-menu [role=menuitemradio][aria-checked=true]", text: /Private pocket/
    assert_select "#household-menu #join-household", false, "no joining from inside the pocket"

    get pocket_path
    assert_equal 1, Household.where(pocket_owner: @kuda).count, "opening again reuses it"
    assert_equal [ @kuda ], pocket.users.to_a
    assert_equal @household.currency_symbol, pocket.currency_symbol
  end

  test "back to the household from the pocket" do
    sign_in_with_household(@kuda, @household)
    get pocket_path
    post switch_household_path(@household)
    follow_redirect!
    assert_select ".hh", text: "Kuda & family"
  end

  test "settings inside the pocket: no members, joining or sample data, and it can be deleted" do
    sign_in_with_household(@kuda, @household)
    get pocket_path
    get settings_section_path("household")
    assert_select "h1", text: "Private pocket"
    assert_select "a[href=?]", memberships_path, false
    assert_select "a[href=?]", new_join_path, false
    assert_select "a#open-pocket", false
    get settings_section_path("danger")
    assert_select "#delete-household h2", text: "Delete your private pocket"

    pocket_id = pocket.id
    delete household_path(pocket_id), params: { confirm_name: "Private" }
    assert_redirected_to root_path
    assert_equal "Private pocket deleted.", flash[:notice]
    perform_enqueued_jobs
    assert_not Household.exists?(pocket_id)
    follow_redirect!
    assert_select ".hh", text: "Kuda & family"
  end

  # --- Landing ----------------------------------------------------------------

  test "a user with a household and a pocket lands on the household" do
    Users::Pocket.find_or_create_for(@kuda, like: @household)
    sign_in_as @kuda
    get root_path
    assert_select ".hh", text: "Kuda & family"
  end

  test "landing prefers a real shared household, then a sample one, and the pocket only when there's nothing else" do
    user = create_user("Solo")
    pocket = Users::Pocket.find_or_create_for(user, like: @household)
    demo = Households::DemoBuilder.call(user: user)
    sign_in_as user
    get root_path
    assert_select ".hh", text: "Sample household"

    Membership.where(household: demo).delete_all
    get root_path
    assert_select ".hh.pocket-mark", text: /Private pocket/
    assert_equal pocket.id, session[:household_id]
  end

  test "an idle pocket closes: the next day starts on the household" do
    sign_in_with_household(@kuda, @household)
    get pocket_path
    get root_path
    assert_select ".hh.pocket-mark"

    travel 13.hours do
      get root_path
      assert_select ".hh", text: "Kuda & family"
    end
  end

  test "the switcher never lists the pocket" do
    other = create_household(user: @kuda, name: "Gogo's house")
    Users::Pocket.find_or_create_for(@kuda, like: @household)
    sign_in_with_household(@kuda, @household)
    get root_path
    assert_select "#household-menu [role=menuitemradio]", 2
    assert_select "#household-menu", text: /Private/, count: 0
    assert_select "#household-menu form[action=?]", switch_household_path(other)
  end

  # --- The partner ------------------------------------------------------------

  test "the partner can't switch to, show or detect the pocket" do
    pay_kuda!
    sign_in_with_household(@rudo, @household)

    post switch_household_path(pocket)
    assert_response :not_found
    delete household_path(pocket), params: { confirm_name: "Private" }
    assert_response :not_found

    spending = env(pocket, "Spending")
    cash_in = pocket.entries.sole
    [ envelope_path(spending), new_envelope_spend_path(spending), entry_path(cash_in), edit_entry_path(cash_in) ].each do |path|
      get path
      assert_response :not_found, "#{path} leaked"
    end
    post reverse_entry_path(cash_in)
    assert_response :not_found

    # The household side: just the spend.
    get root_path
    assert_select ".hh", text: "Kuda & family"
    get entries_path
    assert_select "#activity_entries li.erow-li", 2
    assert_select "#activity_entries", text: /Allowance → Kuda/
    [ "Private", "Spending", "pocket" ].each { |word| assert_no_match word, response.body }

    # Rudo's own pocket link opens Rudo's pocket, never Kuda's.
    get pocket_path
    assert_not_equal pocket.id, session[:household_id]
    assert_equal @rudo.reload.pocket.id, session[:household_id]
  end

  test "the partner sees only what left the household in exports" do
    pay_kuda!
    sign_in_with_household(@rudo, @household)
    get export_path(format: :json)
    assert_response :success
    assert_no_match "Spending", response.body
    assert_no_match "Allowance from", response.body
    assert_match "Allowance → Kuda", response.body
  end

  # --- Nobody joins a pocket --------------------------------------------------

  test "invitations, join codes and member management are 404 inside a pocket" do
    sign_in_with_household(@kuda, @household)
    get pocket_path

    assert_no_enqueued_emails do
      post invitations_path, params: { email: "rudo@example.test" }
    end
    assert_response :not_found
    post join_code_path
    assert_response :not_found
    get memberships_path
    assert_response :not_found
    membership = pocket.memberships.sole
    delete membership_path(membership)
    assert_response :not_found
    post transfer_membership_path(membership)
    assert_response :not_found

    assert_nil pocket.join_code
    assert_empty pocket.invitations
  end

  test "pockets are never joinable, whatever is in the database" do
    p = Users::Pocket.find_or_create_for(@kuda, like: @household)
    p.update_columns(join_code: "ACDEFG", join_code_expires_at: 1.hour.from_now)
    invitation = Invitation.new(household: p, email: "rudo@example.test", invited_by: @kuda)
    assert_not invitation.valid?
    invitation.save!(validate: false)

    sign_in_as @rudo
    post join_path, params: { code: "ACDEFG" }
    assert_response :unprocessable_entity
    get invitation_path(invitation.token)
    assert_response :not_found
    post accept_invitation_path(invitation.token)
    assert_response :not_found
    assert_equal [ @kuda ], p.users.reload.to_a

    assert_raises(ActiveRecord::RecordInvalid) { p.memberships.create!(user: @rudo, role: "member") }
    assert_raises(ActiveRecord::RecordNotFound) { p.regenerate_join_code! }
  end

  # --- Paying an allowance from the web ----------------------------------------

  test "pay allowance from the spend sheet" do
    sign_in_with_household(@rudo, @household)
    get new_envelope_spend_path(@fun)
    assert_select "a[href=?]", new_envelope_allowance_path(@fun)
    get new_envelope_allowance_path(@fun)
    assert_select "input[name='allowance[recipient_id]']", 2

    post envelope_allowances_path(@fun), params: { allowance: { recipient_id: @kuda.id, amount: "25", note: "October" } }
    assert_response :redirect
    assert_equal 2_500, @fun.reload.balance_cents
    assert_equal 2_500, env(pocket, "Spending").balance_cents

    post envelope_allowances_path(@fun), params: { allowance: { recipient_id: create_user("X").id, amount: "1" } }
    assert_response :unprocessable_entity
    assert_select ".err", text: "Pick someone in Kuda & family."
  end

  test "undo from the household activity undoes both sides; the edit pencil is hidden" do
    entry = pay_kuda!
    sign_in_with_household(@rudo, @household)
    get entries_path
    assert_select "##{ActionView::RecordIdentifier.dom_id(entry)} a[href=?]", edit_entry_path(entry), false

    post reverse_entry_path(entry)
    assert_response :redirect
    assert_equal 5_000, @fun.reload.balance_cents
    assert_equal 0, env(pocket, "Spending").balance_cents
  end

  test "no pay allowance from the sample household" do
    demo = Households::DemoBuilder.call(user: @kuda)
    envelope = demo.envelopes.spendable.ordered.first
    sign_in_with_household(@kuda, demo)
    get new_envelope_spend_path(envelope)
    assert_response :success
    assert_select "a[href=?]", new_envelope_allowance_path(envelope), false
    get new_envelope_allowance_path(envelope)
    assert_response :not_found
    post envelope_allowances_path(envelope), params: { allowance: { recipient_id: @kuda.id, amount: "5" } }
    assert_response :not_found
    assert_nil @kuda.reload.pocket
    assert_empty AllowanceTransfer.all
  end

  test "no pay allowance inside the pocket" do
    sign_in_with_household(@kuda, @household)
    get pocket_path
    spending = env(pocket, "Spending")
    get new_envelope_spend_path(spending)
    assert_select "a[href=?]", new_envelope_allowance_path(spending), false
    get new_envelope_allowance_path(spending)
    assert_response :not_found
  end

  # --- Receipts by email --------------------------------------------------------

  test "untokened receipt mail ignores the pocket; the pocket's own address still routes to it" do
    p = Users::Pocket.find_or_create_for(@kuda, like: @household)
    mail = Mail.new(from: @kuda.email_address, to: "#{Receipts::Inbox.local_part}@#{Receipts::Inbox.domain}")
    original = Receipts::Inbox.method(:sender_authenticated?)
    Receipts::Inbox.define_singleton_method(:sender_authenticated?) { |*| true }
    assert_equal @household, Receipts::Inbox.membership_for(mail).household

    pocket_membership = p.memberships.sole
    tokened = Mail.new(from: @kuda.email_address, to: pocket_membership.receipt_email_address)
    assert_equal p, Receipts::Inbox.membership_for(tokened).household
  ensure
    Receipts::Inbox.define_singleton_method(:sender_authenticated?, original) if original
  end
end
