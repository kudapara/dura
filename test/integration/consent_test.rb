require "test_helper"

# Legal D-1 / E-2: core consent before any household records (K-4), the AI
# consent, the emailed copy, and withdrawal (5.4).
class ConsentTest < ActionDispatch::IntegrationTest
  setup do
    @household = create_household
    @user = owner_of(@household)
    # An existing user from before consent existed (K-4).
    Consent.where(user_id: @user.id).delete_all
    Rails.cache.clear
  end

  test "an existing user sees the consent screen before the table and nothing household-scoped runs" do
    sign_in_as @user
    get root_path
    assert_redirected_to consent_path
    get entries_path
    assert_redirected_to consent_path
    post cash_ins_path, params: { cash_in: { cash: "10" } }
    assert_redirected_to consent_path
    get coach_path
    assert_redirected_to consent_path

    get consent_path
    assert_response :success
    assert_select "h1", Consent.text[:core][:heading]
    assert_select "input[type=checkbox][name=core]:not([checked])"
    assert_select "input[type=checkbox][name=ai]:not([checked])"
  end

  test "no household data over the API before consent; who-am-I still answers" do
    token = Session.issue_token!(user: @user, name: "cli", request: nil).token
    auth = { "Authorization" => "Bearer #{token}" }
    get api_v1_households_path, headers: auth
    assert_response :forbidden
    assert_equal "consent_required", response.parsed_body.dig("error", "code")
    get api_v1_household_path(@household), headers: auth
    assert_response :forbidden
    get api_v1_me_path, headers: auth
    assert_response :success
  end

  test "Agree and continue records the consent, the Terms, emails the copy and goes back where they were" do
    sign_in_as @user
    get entries_path
    freeze_time do
      assert_enqueued_email_with ConsentsMailer, :copy, args: [ @user, %w[core ai], Time.current ] do
        post consent_path, params: { core: "1", ai: "1" }, headers: { "User-Agent" => "TestBrowser/1" }
      end
      assert_redirected_to entries_path

      rows = @user.consents.order(:id).to_a
      assert_equal %w[core ai], rows.map(&:kind)
      assert rows.all? { it.version == Consent::VERSION && it.granted_at == Time.current && it.withdrawn_at.nil? }
      assert_equal [ "TestBrowser/1" ], rows.map(&:user_agent).uniq
      assert rows.all? { it.ip_address.present? && it.copy_via == "email" }
      @user.reload
      assert_equal Consent::TERMS_VERSION, @user.terms_version
      assert_equal Time.current, @user.terms_accepted_at
      assert @user.ai_consent?
    end
    get root_path
    assert_response :success
  end

  test "the core box must be ticked; AI stays off unless ticked" do
    sign_in_as @user
    post consent_path, params: { ai: "1" }
    assert_redirected_to consent_path
    assert_equal 0, @user.consents.count

    post consent_path, params: { core: "1" }
    assert_equal %w[core], @user.consents.pluck(:kind)
    assert_not @user.ai_consent?
  end

  test "a second submit writes nothing twice" do
    sign_in_as @user
    post consent_path, params: { core: "1" }
    assert_no_enqueued_emails { post consent_path, params: { core: "1" } }
    assert_equal 1, @user.consents.count
  end

  test "the emailed copy has the exact text, the date and time and the Settings link" do
    at = Time.utc(2026, 10, 28, 16, 42)
    mail = ConsentsMailer.copy(@user, %w[core ai], at)
    assert_equal "Your Dura agreement (version #{Consent::VERSION})", mail.subject
    assert_equal [ @user.email_address ], mail.to
    text = mail.text_part.decoded
    html = CGI.unescapeHTML(mail.html_part.decoded)
    [ :core, :ai ].each do |kind|
      Consent.text[kind][:body].split("\n").reject(&:blank?).each do |line|
        assert_includes text, line
        assert_includes html, line
      end
      assert_includes text, Consent.text[kind][:checkbox]
    end
    assert_includes text, "28 October 2026 at 16:42 UTC"
    assert_includes text, "http://example.com/settings/agreement"
    assert_includes html, "http://example.com/settings/agreement"
  end

  test "Visa users with a placeholder address get no email, an on-screen copy and a download" do
    visa = User.create!(first_name: "V", email_address: User.visa_placeholder_email("sub-1"), password: SecureRandom.base58(24))
    sign_in_as visa
    assert_no_enqueued_emails { post consent_path, params: { core: "1" } }
    assert_equal "screen", visa.consents.last.copy_via
    assert_nil ConsentsMailer.copy(visa, %w[core], Time.current).message.to

    get copy_consent_path
    assert_response :success
    assert_equal "text/plain", response.media_type
    assert_includes response.body, Consent.text[:core][:checkbox]
  end

  test "turning AI off works from the next request" do
    give_consent!(@user, ai: true)
    sign_in_as @user
    assert AiGate.allowed?(household: @household, user: @user)
    patch ai_consent_path, params: { enabled: "0" }
    assert_redirected_to agreement_path
    assert_not AiGate.allowed?(household: @household, user: @user)
    assert_equal %w[core ai ai], @user.consents.order(:id).pluck(:kind)
    assert @user.consents.order(:id).last.withdrawal?

    post coach_messages_path, headers: { "Accept" => "text/vnd.turbo-stream.html" }, params: { message: { content: "Hi" } }
    assert_no_enqueued_jobs(only: Coach::ReplyJob)
    assert_equal "ai_off", CoachMessage.where(role: "assistant").last.status
  end

  test "withdrawing the core consent disables the account, signs out everywhere, marks it for closure and is logged" do
    give_consent!(@user, ai: true)
    token = Session.issue_token!(user: @user, name: "cli", request: nil).token
    sign_in_as @user

    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    original = Rails.logger
    Rails.logger = logger
    freeze_time do
      delete consent_path
      assert_redirected_to new_session_path
      @user.reload
      assert_equal Time.current, @user.disabled_at
      assert_equal Time.current, @user.closure_requested_at
    end
    Rails.logger = original

    assert_equal 0, @user.sessions.count
    rows = @user.consents.order(:id).last(2)
    assert_equal %w[ai core], rows.map(&:kind)
    assert rows.all?(&:withdrawal?)
    assert_match(/"event":"consent.withdrawn","user_id":#{@user.id},"kind":"core"/, log.string)
    assert_match(/"event":"account.disabled","user_id":#{@user.id}/, log.string)

    get root_path
    assert_response :success # signed out: the public landing page
    assert_select ".hh", 0
    get api_v1_me_path, headers: { "Authorization" => "Bearer #{token}" }
    assert_response :unauthorized
    post session_path, params: { email_address: @user.email_address, password: "password123" }
    assert_response :unprocessable_entity
  end

  test "consent rows are append-only" do
    row = give_consent!(@user).consents.last
    assert_raises(ActiveRecord::ReadOnlyRecord) { row.update!(version: "other") }
    assert_raises(ActiveRecord::StatementInvalid) do
      Consent.transaction(requires_new: true) { Consent.where(id: row.id).update_all(version: "other") }
    end
    assert_equal Consent::VERSION, row.reload.version
  end

  test "an emailed receipt from someone without the core consent is not stored" do
    membership = @household.memberships.find_by!(user: @user)
    mail = Mail.new(to: membership.receipt_email_address, from: @user.email_address, subject: "Receipt", body: "OK Mart Bread 1.20")
    assert_no_difference -> { ReceiptScan.count } do
      ActionMailbox::InboundEmail.create_and_extract_message_id!(mail.to_s).route
    end
  end

  test "the consent text file exists for the current version" do
    assert Consent.text[:core][:body].start_with?("Dura stores your money records")
    assert_includes Consent.text[:ai][:body], "even if they haven't said yes themselves"
  end
end
