require "test_helper"

# Sign in with Muchiround Visa (dual-run). The Visa side is FakeVisaClient.
class VisaAuthTest < ActionDispatch::IntegrationTest
  test "the Visa button is hidden and the routes are off when Visa is not configured" do
    with_visa(configured: false) do
      get new_session_path
      assert_select "form.visa-sign-in", 0
      assert_select "form[action='#{session_path}'] button[type=submit].btn.pri", text: "Sign in"
      get new_registration_path
      assert_select "form.visa-sign-in", 0

      post visa_sign_in_path
      assert_redirected_to new_session_path
      assert_equal "Muchiround ID sign-in isn't switched on yet.", flash[:alert]

      sign_in_as owner_of(create_household)
      get account_path
      assert_select "#visa-link", 0
    end
  end

  test "Visa is the primary sign-in button when configured; email sign-in stays" do
    with_visa do
      get new_session_path
      assert_select "form.visa-sign-in[action='#{visa_sign_in_path}'] button.btn.pri", text: /Continue with Muchiround ID/
      assert_select "a.visa-about[href='https://id.muchiround.com'][target=_blank][rel=noopener]", text: "What is Muchiround ID?"
      assert_select "form[action='#{session_path}'] button[type=submit].btn.pri", 0
      assert_select "form[action='#{session_path}'] button[type=submit]", text: "Sign in with email"
      assert_select "a#use-magic-link"
      get new_session_path(via: "link")
      assert_select "form[action='#{magic_link_path}']"
      get new_registration_path
      assert_select "form.visa-sign-in"
    end
  end

  test "a user already linked to the Visa signs straight in" do
    household = create_household
    user = owner_of(household)
    user.update!(visa_sub: "sub-linked")

    with_visa do
      assert_no_enqueued_emails do
        visa_round_trip(sub: "sub-linked", email: "someone-else@example.test", email_verified: true)
      end
      assert_redirected_to root_path
      assert_equal user, signed_in_user
      get root_path
      assert_select ".tbl"
    end
  end

  test "a verified Visa email is only an offer: nothing links until Link my account" do
    user = owner_of(create_household(user: create_user(email: "kuda@example.test")))

    with_visa do
      assert_no_enqueued_emails do
        visa_round_trip(sub: "sub-new", email: "Kuda@Example.test", email_verified: true)
      end
      assert_redirected_to visa_confirm_path
      assert_nil user.reload.visa_sub
      assert_nil signed_in_user

      follow_redirect!
      assert_response :success
      assert_select "h1", text: "Link your Muchiround ID to this Dura account"
      assert_select ".visa-notice li", text: /household budgets and entries\) stays in Dura/
      assert_select "#visa-operators", text: /Dura is run by #{Visa::DURA_OPERATOR}\. Muchiround ID is run by #{Visa::VISA_OPERATOR}\./
      assert_select "form[action='#{visa_confirm_path}'] button", text: "Link my account"
      assert_select "form[action='#{visa_confirm_path}'] input[name=_method][value=delete]"

      freeze_time do
        assert_enqueued_email_with VisaMailer, :linked, args: [ user ] do
          post visa_confirm_path
        end
        assert_redirected_to root_path
        user.reload
        assert_equal "sub-new", user.visa_sub
        assert_equal Time.current, user.visa_linked_at
        assert_equal Visa::LINK_NOTICE_VERSION, user.visa_link_notice_version
        assert_equal user, signed_in_user
      end
    end
  end

  test "Not now on a sign-in link offer leaves the account unlinked and signed out" do
    user = create_user(email: "kuda@example.test")

    with_visa do
      visa_round_trip(sub: "sub-new", email: "kuda@example.test", email_verified: true)
      assert_no_enqueued_emails { delete visa_confirm_path }
      assert_redirected_to new_session_path
      assert_nil user.reload.visa_sub
      assert_nil user.visa_linked_at
      assert_nil signed_in_user

      # The offer is gone: accepting afterwards does nothing.
      post visa_confirm_path
      assert_redirected_to new_session_path
      assert_nil user.reload.visa_sub
    end
  end

  test "a link offer expires after 30 minutes" do
    user = create_user(email: "kuda@example.test")

    with_visa do
      visa_round_trip(sub: "sub-new", email: "kuda@example.test", email_verified: true)
      travel 31.minutes do
        post visa_confirm_path
        assert_redirected_to new_session_path
        assert_equal VisaAuthController::EXPIRED, flash[:alert]
        assert_nil user.reload.visa_sub
        assert_nil signed_in_user
      end

      visa_round_trip(sub: "sub-fresh", email: "fresh@example.test", email_verified: true)
      assert_redirected_to visa_welcome_path
      travel 31.minutes do
        assert_no_difference -> { User.count } do
          post visa_welcome_path
        end
        assert_equal VisaAuthController::EXPIRED, flash[:alert]
      end
    end
  end

  test "a link offer is void if the account's email changed before Link my account" do
    user = create_user(email: "kuda@example.test")

    with_visa do
      visa_round_trip(sub: "sub-new", email: "kuda@example.test", email_verified: true)
      user.update!(email_address: "moved@example.test")
      post visa_confirm_path
      assert_redirected_to new_session_path
      assert_equal Visa::Resolve::UNMATCHED, flash[:alert]
      assert_nil user.reload.visa_sub
      assert_nil signed_in_user
    end
  end

  test "a link offer is refused once the account is switched off" do
    user = create_user(email: "kuda@example.test")

    with_visa do
      visa_round_trip(sub: "sub-new", email: "kuda@example.test", email_verified: true)
      user.update!(disabled_at: Time.current)
      post visa_confirm_path
      assert_redirected_to new_session_path
      assert_equal Visa::Resolve::DISABLED, flash[:alert]
      assert_nil user.reload.visa_sub
      assert_nil signed_in_user
    end
  end

  test "a link offer never re-links an account that meanwhile got a different Visa" do
    user = create_user(email: "kuda@example.test")

    with_visa do
      visa_round_trip(sub: "sub-new", email: "kuda@example.test", email_verified: true)
      user.update!(visa_sub: "sub-other")
      post visa_confirm_path
      assert_redirected_to new_session_path
      assert_equal Visa::Link::LINKED_ELSEWHERE, flash[:alert]
      assert_equal "sub-other", user.reload.visa_sub
      assert_nil signed_in_user
    end
  end

  test "an unverified Visa email never links, even when it matches" do
    user = create_user(email: "kuda@example.test")

    with_visa do
      [ false, nil, "true" ].each do |verified|
        assert_no_difference -> { User.count } do
          visa_round_trip(sub: "sub-attacker", email: "kuda@example.test", email_verified: verified)
        end
        assert_redirected_to new_session_path
        assert_equal Visa::Resolve::UNMATCHED, flash[:alert]
        assert_nil user.reload.visa_sub, "linked on email_verified=#{verified.inspect}"
        assert_nil signed_in_user
      end
    end
  end

  test "a verified email already linked to another Visa does not move the link" do
    user = create_user(email: "kuda@example.test")
    user.update!(visa_sub: "sub-original")

    with_visa do
      visa_round_trip(sub: "sub-other", email: "kuda@example.test", email_verified: true)
      assert_redirected_to new_session_path
      assert_equal "sub-original", user.reload.visa_sub
      assert_nil signed_in_user
    end
  end

  test "a new Visa user sees the notice, then gets a Dura account and goes on to create or join a household" do
    with_visa do
      assert_no_difference -> { User.count } do
        visa_round_trip(sub: "sub-fresh", email: "new@example.test", email_verified: true, name: "Tendai Moyo")
      end
      assert_redirected_to visa_welcome_path
      assert_nil signed_in_user

      follow_redirect!
      assert_response :success
      assert_select ".hint", text: /signed in to Muchiround ID as Tendai/
      assert_select ".visa-notice li", text: /household budgets and entries\) stays in Dura/
      assert_select "#visa-operators", text: /Muchiround ID is run by #{Visa::VISA_OPERATOR}/
      assert_select "form[action='#{visa_welcome_path}'] button", text: "Link my account"

      freeze_time do
        assert_difference -> { User.count }, 1 do
          assert_no_enqueued_emails { post visa_welcome_path }
        end
        assert_redirected_to new_household_path
        user = User.find_by!(visa_sub: "sub-fresh")
        assert_equal "new@example.test", user.email_address
        assert_equal "Tendai", user.first_name
        assert_equal Time.current, user.visa_linked_at
        assert_equal Visa::LINK_NOTICE_VERSION, user.visa_link_notice_version
        assert_equal user, signed_in_user
      end

      follow_redirect!
      assert_redirected_to consent_path
      post consent_path, params: { core: "1" }
      follow_redirect!
      assert_select "a[href='#{new_join_path}']", text: "I have a join code"
    end
  end

  test "Not now on the welcome notice makes no Dura account and keeps nothing" do
    with_visa do
      visa_round_trip(sub: "sub-fresh", email: "new@example.test", email_verified: true)
      assert_no_difference -> { User.count } do
        delete visa_welcome_path
      end
      assert_redirected_to new_session_path
      assert_nil session[:visa_pending]
      assert_nil signed_in_user
      assert_no_difference -> { User.count } do
        post visa_welcome_path
      end
    end
  end

  test "an invitation link survives the welcome notice: Dura's invitation flow still decides" do
    household = create_household
    invitation = household.invitations.create!(email: "new@example.test", invited_by: owner_of(household))
    with_visa do
      get invitation_path(invitation.token)
      visa_round_trip({ sub: "sub-invited", email: "new@example.test", email_verified: true }, params: { return_to: invitation_path(invitation.token) })
      assert_redirected_to visa_welcome_path
      post visa_welcome_path
      assert_redirected_to invitation_path(invitation.token)
      assert_not User.find_by!(visa_sub: "sub-invited").households.include?(household)
    end
  end

  test "a new Visa user with an unverified email gets a placeholder address, not theirs" do
    with_visa do
      visa_round_trip(sub: "sub-unverified", email: "victim@example.test", email_verified: false, username: "tendai")
      assert_redirected_to visa_welcome_path
      post visa_welcome_path
      user = User.find_by!(visa_sub: "sub-unverified")
      assert_equal User.visa_placeholder_email("sub-unverified"), user.email_address
      assert_not user.reachable_by_email?
      assert_equal "tendai", user.first_name
      assert_redirected_to new_household_path
    end
  end

  test "a disabled user is refused after the Visa callback" do
    linked = create_user(email: "linked@example.test")
    linked.update!(visa_sub: "sub-banned", disabled_at: Time.current)
    by_email = create_user(email: "banned@example.test")
    by_email.update!(disabled_at: Time.current)

    with_visa do
      visa_round_trip(sub: "sub-banned")
      assert_redirected_to new_session_path
      assert_equal Visa::Resolve::DISABLED, flash[:alert]
      assert_nil signed_in_user

      assert_no_enqueued_emails do
        visa_round_trip(sub: "sub-banned-2", email: "banned@example.test", email_verified: true)
      end
      assert_equal Visa::Resolve::DISABLED, flash[:alert]
      assert_nil by_email.reload.visa_sub
      assert_nil signed_in_user
    end
  end

  test "disabled users are switched off for password sign-in, existing sessions and API tokens" do
    user = create_user(email: "off@example.test")
    token = Session.issue_token!(user: user, name: "CLI").token
    sign_in_as user
    user.update!(disabled_at: Time.current)

    get settings_path
    assert_redirected_to new_session_path

    post session_path, params: { email_address: "off@example.test", password: "password123" }
    assert_response :unprocessable_entity

    get "/api/v1/me", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :unauthorized
  end

  test "return_to is honoured only for local paths" do
    user = create_user
    user.update!(visa_sub: "sub-rt")
    with_visa do
      visa_round_trip({ sub: "sub-rt" }, params: { return_to: "/entries" })
      assert_redirected_to "/entries"

      [ "//evil.example/x", "https://evil.example/x", "/\\evil.example" ].each do |bad|
        visa_round_trip({ sub: "sub-rt" }, params: { return_to: bad })
        assert_redirected_to root_path, "followed #{bad}"
      end
    end
  end

  test "a page that asked for sign-in is where Visa sends you back" do
    user = owner_of(create_household)
    user.update!(visa_sub: "sub-back")
    with_visa do
      get entries_path
      assert_redirected_to new_session_path
      visa_round_trip(sub: "sub-back")
      assert_redirected_to entries_path
    end
  end

  test "the callback resets the session" do
    user = create_user
    user.update!(visa_sub: "sub-reset")
    with_visa do
      FakeVisaClient.claims = { sub: "sub-reset" }
      post visa_sign_in_path, params: { return_to: "/entries" }
      before = session.id.to_s
      assert session[:visa_return_to]
      get visa_callback_path(code: "c", state: "s")
      assert_not_equal before, session.id.to_s
      assert_nil session[:visa_return_to]
      assert session[:signed_in_with_visa]
    end
  end

  test "a failed Visa callback signs nobody in" do
    with_visa do
      FakeVisaClient.fail_callback = true
      assert_no_difference -> { User.count } do
        visa_round_trip(sub: "sub-x", email: "x@example.test", email_verified: true)
      end
      assert_redirected_to new_session_path
      assert_equal "We couldn't sign you in with Muchiround ID. Please try again.", flash[:alert]
      assert_nil signed_in_user
    end
  end

  test "signed-in users link their Visa from Settings" do
    household = create_household
    user = owner_of(household)
    sign_in_as user

    with_visa do
      get account_path
      assert_select "#visa-link"

      assert_no_enqueued_emails do
        visa_round_trip({ sub: "sub-from-settings", email: "unrelated@example.test", email_verified: false }, start: visa_link_path)
      end
      assert_redirected_to visa_confirm_path
      assert_nil user.reload.visa_sub

      follow_redirect!
      assert_select ".hint", text: "One account for every Muchiround app"
      assert_select ".visa-notice"

      freeze_time do
        assert_enqueued_email_with VisaMailer, :linked, args: [ user ] do
          post visa_confirm_path
        end
        assert_redirected_to account_path
        user.reload
        assert_equal "sub-from-settings", user.visa_sub
        assert_equal Time.current, user.visa_linked_at
        assert_equal Visa::LINK_NOTICE_VERSION, user.visa_link_notice_version
        assert_equal user, signed_in_user
      end

      follow_redirect!
      assert_select "#visa-link", 0
      assert_select "#visa-status", text: /Linked to Muchiround ID/
    end
  end

  test "Not now on a Settings link offer leaves the account unlinked and signed in" do
    user = owner_of(create_household)
    sign_in_as user

    with_visa do
      visa_round_trip({ sub: "sub-from-settings" }, start: visa_link_path)
      assert_redirected_to visa_confirm_path
      delete visa_confirm_path
      assert_redirected_to account_path
      assert_nil user.reload.visa_sub
      assert_equal user, signed_in_user
    end
  end

  test "a Settings link offer can't be accepted from another Dura session" do
    asker = owner_of(create_household)
    other = owner_of(create_household)
    sign_in_as asker

    with_visa do
      visa_round_trip({ sub: "sub-from-settings" }, start: visa_link_path)
      assert_redirected_to visa_confirm_path

      sign_in_as other
      get visa_confirm_path
      assert_redirected_to new_session_path
      post visa_confirm_path
      assert_redirected_to new_session_path
      assert_nil asker.reload.visa_sub
      assert_nil other.reload.visa_sub
    end
  end

  test "Visa is asked for exactly openid profile email, on sign-in and on link" do
    expected = { "scope" => "openid profile email" }
    assert_equal %w[openid profile email], Visa.client_config.scopes
    with_visa do
      post visa_sign_in_path
      assert_equal expected, FakeVisaClient.last_extra_params
      assert_equal "openid profile email", Rack::Utils.parse_query(URI(response.location).query)["scope"]

      FakeVisaClient.last_extra_params = nil
      sign_in_as owner_of(create_household)
      post visa_link_path
      assert_equal expected, FakeVisaClient.last_extra_params
    end
  end

  test "linking a Visa that belongs to another Dura account is refused" do
    create_user.update!(visa_sub: "sub-taken")
    user = owner_of(create_household)
    sign_in_as user

    with_visa do
      visa_round_trip({ sub: "sub-taken" }, start: visa_link_path)
      assert_redirected_to account_path
      assert_equal "That Muchiround ID is already linked to another Dura account.", flash[:alert]
      assert_nil user.reload.visa_sub
    end
  end

  test "linking needs a Dura sign-in" do
    with_visa do
      post visa_link_path
      assert_redirected_to new_session_path
    end
  end

  test "Visa sign-out ends the Dura session and the Visa session" do
    user = owner_of(create_household)
    user.update!(visa_sub: "sub-out")
    with_visa do
      visa_round_trip(sub: "sub-out")
      get settings_path
      assert_select "form[action='#{visa_sign_out_path}']"

      assert_difference -> { user.sessions.count }, -1 do
        delete visa_sign_out_path
      end
      assert_response :see_other
      uri = URI(response.location)
      assert_equal "https://visa.test/oidc/session/end", "#{uri.scheme}://#{uri.host}#{uri.path}"
      query = Rack::Utils.parse_query(uri.query)
      assert_equal "dura-test-client", query["client_id"]
      assert_equal new_session_url, query["post_logout_redirect_uri"]
      assert_nil signed_in_user
    end
  end

  test "password sign-in still works during dual-run" do
    with_visa do
      user = create_user(email: "dual@example.test")
      post session_path, params: { email_address: "dual@example.test", password: "password123" }
      assert_redirected_to root_path
      assert_equal user, signed_in_user
    end
  end

  test "a Visa from an account that asked to close links to another Dura account straight away" do
    household = create_household
    closing = create_user("Closing", email: "closing@example.test")
    household.memberships.create!(user: closing, role: "member")
    closing.update_columns(visa_sub: "sub-moving", visa_linked_at: 1.day.ago, visa_link_notice_version: Visa::LINK_NOTICE_VERSION)
    Users::Closure.request!(closing)
    assert_nil closing.reload.visa_sub

    other = owner_of(create_household)
    sign_in_as other
    with_visa do
      visa_round_trip({ sub: "sub-moving" }, start: visa_link_path)
      assert_redirected_to visa_confirm_path
      post visa_confirm_path
      assert_redirected_to account_path
      assert_equal "sub-moving", other.reload.visa_sub
    end
  end
end
