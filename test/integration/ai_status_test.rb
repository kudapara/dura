require "test_helper"

# Legal 5.6 K-5 mitigations on screen: household AI status for every member
# (Q-1), each member's own status (Q-2), the 5.2 "already on" line, AI status
# before joining (Q-4) and the "<name> turned on AI" notice (Q-6). Plus the
# Settings AI switch and the per-household export offered before withdrawal.
class AiStatusTest < ActionDispatch::IntegrationTest
  setup do
    @rudo = create_user("Rudo")
    @household = create_household(user: @rudo, name: "Moyo family")
    @tendai = create_user("Tendai")
    @household.memberships.create!(user: @tendai, role: "member")
    Rails.cache.clear
  end

  test "Q-1/Q-2: every member sees whether household AI is on, who turned it on, and their own status" do
    sign_in_with_household @tendai, @household
    get settings_section_path("privacy")
    assert_select "#household-ai", text: "AI is off for this household."
    assert_select "#your-ai", text: /Your AI: off/

    give_ai_consent!(@rudo)
    get settings_section_path("privacy")
    assert_select "#household-ai", text: "AI is on for this household. Turned on by Rudo."
    assert_select "#your-ai", text: /Your AI: off/

    get agreement_path
    assert_select "#agreement-ai h2", text: /Your AI: off/
    assert_select "#agreement-ai", text: /You don't use the coach or receipt reading\./
    # Said once, in plain words, in the household list (no separate "still on" line).
    assert_select "#agreement-ai", text: /AI is still on/, count: 0
    assert_select "#agreement-households li", 1
    assert_select "#agreement-households li .ai-still-sent", "Your entries in Moyo family are still sent for the weekly " \
      "check-in and emailed receipts, because Rudo turned AI on there."
    assert_select "#ai-on[disabled]"
    assert_select "#ai-on + .consent-hint", "Tick the box above to continue."

    # People see "Version 1.2"; the raw id is small reference text only.
    assert_select "#agreement-version", text: /\AVersion #{Regexp.escape(Consent::VERSION_NAME)}, agreed on /
    assert_select ".consent-ref", "Reference: #{Consent::VERSION}"
    assert_select "details.consent-read summary", text: "Read the text"

    give_ai_consent!(@tendai)
    get agreement_path
    assert_select "#agreement-households li", text: /Moyo family.*AI is on for this household\. Turned on by Rudo and Tendai\./m
    assert_select ".ai-still-sent", 0
  end

  test "Q-5 on screen: a member who left stops counting at once" do
    with_coach_configured(true) do
      give_ai_consent!(@rudo)
      other = create_user("Chipo", ai: true)
      @household.memberships.create!(user: other, role: "member")
      sign_in_with_household @tendai, @household
      get coach_path
      assert_select "#coach-ai-status", text: "AI is on for this household. Turned on by Rudo and Chipo."

      @household.memberships.find_by!(user: other).destroy!
      get coach_path
      assert_select "#coach-ai-status", text: "AI is on for this household. Turned on by Rudo."
    end
  end

  test "the 5.2 box tells someone AI is already on, and by whom" do
    give_ai_consent!(@rudo)
    Consent.where(user_id: @tendai.id).delete_all
    sign_in_as @tendai
    get consent_path
    assert_select "#consent-ai .ai-line", text: "AI is already on in Moyo family, turned on by Rudo."
    assert_select "#consent-submit[disabled]"
  end

  test "the coach shows the off message instead of the input when your AI is off" do
    with_coach_configured(true) do
      give_ai_consent!(@rudo)
      sign_in_with_household @tendai, @household
      get coach_path
      assert_select "#coach-ai-off", text: /#{Regexp.escape(AiGate::OFF_MESSAGE)}/
      assert_select "#coach-ai-off a[href=?]", agreement_path
      assert_select "input[name='message[content]']", 0

      give_ai_consent!(@tendai)
      get coach_path
      assert_select "#coach-ai-off", 0
      assert_select "input[name='message[content]']", 1
    end
  end

  test "turning AI on in Settings needs the ticked 5.2 box" do
    sign_in_with_household @tendai, @household
    patch ai_consent_path, params: { enabled: "1" }
    assert_redirected_to agreement_path
    assert_not @tendai.ai_consent?

    patch ai_consent_path, params: { enabled: "1", ai: "1" }
    assert @tendai.ai_consent?
    follow_redirect!
    assert_select "#agreement-ai h2", text: /Your AI: on/
    assert_select "#ai-off"
  end

  test "Q-4: the invitation screen shows AI status before joining" do
    invitation = @household.invitations.create!(email: "new@example.test", invited_by: @rudo)
    get invitation_path(invitation.token)
    assert_select "#join-ai-notice", 0

    give_ai_consent!(@rudo)
    get invitation_path(invitation.token)
    assert_select "#join-ai-notice", text: "AI is on in this household (turned on by Rudo). " \
      "Its weekly check-in and emailed receipts are read by AI, including entries you make."
  end

  test "Q-4: a join code to a household with AI on asks for confirmation first" do
    give_ai_consent!(@rudo)
    code = @household.regenerate_join_code!
    chipo = create_user("Chipo")
    create_household(user: chipo, name: "Chipo's")
    sign_in_as chipo

    post join_path, params: { code: code }
    assert_response :success
    assert_select "#join-ai-notice", text: /AI is on in this household \(turned on by Rudo\)/
    assert_not @household.memberships.exists?(user: chipo)

    post join_path, params: { code: code, confirm: "1" }
    assert_redirected_to root_path
    assert @household.memberships.exists?(user: chipo)
  end

  test "Q-4: no extra step when AI is off" do
    code = @household.regenerate_join_code!
    chipo = create_user("Chipo")
    create_household(user: chipo, name: "Chipo's")
    sign_in_as chipo
    post join_path, params: { code: code }
    assert_redirected_to root_path
    assert @household.memberships.exists?(user: chipo)
  end

  test "Q-6: the others see '<name> turned on AI' on the table until they dismiss it" do
    sign_in_with_household @tendai, @household
    get root_path
    assert_select "#ai-notice", 0

    travel 1.minute
    give_ai_consent!(@rudo)
    get root_path
    assert_select "#ai-notice", text: /Rudo turned on AI for Moyo family\./

    delete ai_notice_path
    assert_redirected_to root_path
    get root_path
    assert_select "#ai-notice", 0

    # Rudo doesn't get told about himself.
    sign_in_with_household @rudo, @household
    get root_path
    assert_select "#ai-notice", 0
  end

  test "Q-6: joining a household where AI was already on raises no notice (Q-4 said so)" do
    give_ai_consent!(@rudo)
    travel 1.minute
    chipo = create_user("Chipo")
    @household.memberships.create!(user: chipo, role: "member")
    sign_in_with_household chipo, @household
    get root_path
    assert_select "#ai-notice", 0
  end

  test "Q-6: someone who already had AI on joins: the existing members are told" do
    travel 1.minute
    chipo = create_user("Chipo", ai: true)
    travel 1.minute
    @household.memberships.create!(user: chipo, role: "member")
    sign_in_with_household @tendai, @household
    get root_path
    assert_select "#ai-notice", text: /Chipo turned on AI/
  end

  test "Settings > Your agreement offers each household's export before withdrawal" do
    sign_in_with_household @tendai, @household
    get agreement_path
    assert_select "#agreement-withdraw a[href=?]", export_path(format: :csv, household_id: @household.id)
    assert_select "#agreement-withdraw #withdraw[disabled]"

    get export_path(format: :csv, household_id: @household.id)
    assert_response :success
    assert_equal "text/csv", response.media_type

    stranger = create_household(name: "Elsewhere")
    get export_path(format: :csv, household_id: stranger.id)
    assert_response :not_found
  end

  test "a Visa user with no email sees the copy on screen right after agreeing" do
    visa = User.create!(first_name: "V", email_address: User.visa_placeholder_email("sub-9"), password: SecureRandom.base58(24))
    sign_in_as visa
    post consent_path, params: { core: "1" }
    assert_response :success
    assert_select "#consent-agreed a[href=?]", copy_consent_path
    assert_select "#consent-agreed", text: /#{Regexp.escape(Consent.text[:core][:checkbox])}/
  end

  test "with no AI service connected the coach shows one off state, not AI is on above coach is off" do
    give_ai_consent!(@rudo)
    sign_in_with_household @rudo, @household
    with_coach_configured(false) { get coach_path }
    assert_select "#coach-off", text: /The coach is off/
    assert_select "#coach-ai-status", 0
    assert_select ".chips button", 0
    assert_select "input[name='message[content]']", 0
  end
end
