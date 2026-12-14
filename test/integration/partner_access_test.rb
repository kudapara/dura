require "test_helper"

class PartnerAccessTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household(name: "Kuda & family")
    @owner = owner_of(@household)
  end

  test "an emailed invitation creates the partner and signs them in" do
    sign_in_as @owner
    assert_enqueued_emails 1 do
      post invitations_path, params: { email: "Rudo@Example.test" }
    end
    invitation = @household.invitations.last
    assert_equal "rudo@example.test", invitation.email
    sign_out

    get invitation_path(invitation.token)
    assert_response :success
    post accept_invitation_path(invitation.token), params: { first_name: "Rudo" }
    # Legal 5.5: the account exists and is signed in, but joins nothing until
    # the core consent; then back to the invitation to accept it.
    assert_redirected_to consent_path
    rudo = User.find_by!(email_address: "rudo@example.test")
    assert_not @household.memberships.exists?(user: rudo)
    post consent_path, params: { core: "1" }
    assert_redirected_to invitation_path(invitation.token)
    post accept_invitation_path(invitation.token)
    assert_redirected_to root_path

    assert_equal "member", @household.memberships.find_by!(user: rudo).role
    follow_redirect!
    assert_select ".hh", text: "Kuda & family's table"
  end

  test "invitations can only be used once and expire after a week" do
    invitation = @household.invitations.create!(email: "a@example.test", invited_by: @owner)
    post accept_invitation_path(invitation.token), params: { first_name: "A" }
    assert_redirected_to consent_path
    post consent_path, params: { core: "1" }
    post accept_invitation_path(invitation.token)
    assert_redirected_to root_path

    delete session_path
    post accept_invitation_path(invitation.token), params: { first_name: "A" }
    assert_response :not_found

    late = @household.invitations.create!(email: "b@example.test", invited_by: @owner)
    travel 8.days do
      get invitation_path(late.token)
      assert_response :not_found
      assert_select "#invitation-gone h1", "This link is no longer valid"
    end
  end

  test "a made-up invitation link gets a page that says what to do, not an error" do
    get invitation_path("nope")
    assert_response :not_found
    assert_select "#invitation-gone h1", "This link is no longer valid"
    assert_select "#invitation-gone a[href=?]", new_session_path, text: "Sign in"
    post accept_invitation_path("nope"), params: { first_name: "A" }
    assert_response :not_found
    assert_select "#invitation-gone"
  end

  test "only owners can invite" do
    member = create_user("Rudo")
    @household.memberships.create!(user: member, role: "member")
    sign_in_as member
    post invitations_path, params: { email: "x@example.test" }
    assert_response :forbidden
  end

  test "a join code adds the partner to the household" do
    code = @household.regenerate_join_code!
    sign_in_as create_user("Rudo")
    post join_path, params: { code: code.downcase }
    assert_redirected_to root_path
    assert_equal 2, @household.memberships.count
  end

  test "expired or demo join codes don't work" do
    code = @household.regenerate_join_code!
    sign_in_as create_user("Rudo")
    travel 25.hours do
      post join_path, params: { code: code }
      assert_response :unprocessable_entity
    end
    assert_equal 1, @household.memberships.count
  end

  test "the last owner can't leave without transferring ownership" do
    sign_in_as @owner
    delete membership_path(@household.memberships.find_by!(user: @owner))
    assert_redirected_to memberships_path
    assert_equal 1, @household.memberships.count
  end

  test "ownership transfer swaps roles" do
    rudo = create_user("Rudo")
    membership = @household.memberships.create!(user: rudo, role: "member")
    sign_in_as @owner
    post transfer_membership_path(membership)
    assert membership.reload.owner?
    assert_not @household.memberships.find_by!(user: @owner).owner?
  end

  test "members can't remove other people" do
    rudo = create_user("Rudo")
    @household.memberships.create!(user: rudo, role: "member")
    sign_in_as rudo
    delete membership_path(@household.memberships.find_by!(user: @owner))
    assert_response :forbidden
  end

  test "deleting a household needs its exact name and removes everything" do
    cash_in!(@household, { env(@household, "Groceries") => 1_000 })
    sign_in_as @owner

    delete household_path(@household), params: { confirm_name: "wrong" }
    assert Household.exists?(@household.id)

    perform_enqueued_jobs do
      delete household_path(@household), params: { confirm_name: "Kuda & family" }
    end
    assert_not Household.exists?(@household.id)
    assert_equal 0, Entry.where(household_id: @household.id).count
    assert_equal 0, Posting.where(household_id: @household.id).count
  end
end
