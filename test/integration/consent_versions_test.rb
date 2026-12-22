require "test_helper"

# Legal 4.13 C / Nick N19: Privacy Notice Version 1.1 gave the consent text a
# new id (dura-consent-2026-10-28c) only because the 5.1 checkbox names the
# notice version. Legal's mukando rulings (sections 5.4 and 6) do the same for
# Privacy 1.2 / Terms 1.1: dura-consent-2026-10-29. Legal D2 (2026-12-11) does
# it again for Privacy 1.3 (bills, reminders, push, the calendar link):
# dura-consent-2026-12-11. Legal (2026-12-14) does it once more for Privacy 1.4
# (the coach drafts changes you confirm): dura-consent-2026-12-14, and again the
# same day for Privacy 1.5 (the coach reads shopping lists): dura-consent-2026-12-14b.
# Grants of -12-14, -12-11, -29, -28c and -28b (core AND ai) stay valid, so
# nobody is asked again, API tokens keep working and household AI stays on. New
# grants and withdrawals record -12-14b. Then Privacy 1.6 (2026-12-20, the
# coach may use any household record, and what the household buys item by
# item): dura-consent-2026-12-20, with -12-14b kept valid in the same way.
# Then Privacy 1.7 (2026-12-21, notifications): dura-consent-2026-12-21, which
# only names the new notice version; -12-20 stays valid.
# Then Privacy 1.8 (2026-12-22, more notifications): dura-consent-2026-12-22,
# again only the notice version; -12-21 stays valid.
class ConsentVersionsTest < ActionDispatch::IntegrationTest
  OLD = "dura-consent-2026-10-28b".freeze

  setup do
    @rudo = create_user("Rudo", consent: false)
    @household = create_household(user: @rudo, name: "Moyo family")
    @tendai = create_user("Tendai", consent: false)
    @household.memberships.create!(user: @tendai, role: "member")
    Rails.cache.clear
  end

  def agree_to_old_text!(user, ai: true)
    user.consents.create!(kind: "core", version: OLD, granted_at: 2.days.ago, copy_via: "email")
    user.consents.create!(kind: "ai", version: OLD, granted_at: 2.days.ago, copy_via: "email") if ai
    user
  end

  test "the versions: -12-22 is current, -12-21, -12-20, -12-14b, -12-14, -12-11, -29, -28c and -28b are still accepted, the Terms are 1.1 and the notice is 1.8" do
    assert_equal "dura-consent-2026-12-22", Consent::VERSION
    assert_equal [ "dura-consent-2026-12-22", "dura-consent-2026-12-21", "dura-consent-2026-12-20", "dura-consent-2026-12-14b", "dura-consent-2026-12-14", "dura-consent-2026-12-11", "dura-consent-2026-10-29", "dura-consent-2026-10-28c", OLD ], Consent::ACCEPTED_VERSIONS
    assert_equal "1.8", Consent::VERSION_NAME
    assert_equal "1.7", Consent.version_name("dura-consent-2026-12-21")
    assert_equal "1.6", Consent.version_name("dura-consent-2026-12-20")
    assert_equal "1.5", Consent.version_name("dura-consent-2026-12-14b")
    assert_equal "1.4", Consent.version_name("dura-consent-2026-12-14")
    assert_equal "1.3", Consent.version_name("dura-consent-2026-12-11")
    assert_equal "1.2", Consent.version_name("dura-consent-2026-10-29")
    assert_equal "1.1", Consent.version_name("dura-consent-2026-10-28c")
    assert_equal "1.0", Consent.version_name(OLD)
    assert_equal "1.1", Consent::TERMS_VERSION
    assert_equal "1.8", Consent::PRIVACY_VERSION
    Consent::ACCEPTED_VERSIONS.each { assert Consent.text(it)[:core][:checkbox].present? }
  end

  test "the -28c text differs from -28b only in the notice version the checkbox names" do
    old, new = Consent.text(OLD), Consent.text("dura-consent-2026-10-28c")
    assert_equal old[:core][:checkbox].sub("(version 1.0)", "(version 1.1)"), new[:core][:checkbox]
    assert_includes new[:core][:checkbox], "Privacy Notice (version 1.1)."
    assert_equal old.merge(core: old[:core].except(:checkbox)), new.merge(core: new[:core].except(:checkbox))
  end

  test "rulings 5.4: the -29 text differs from -28c only in the notice and terms versions" do
    old, new = Consent.text("dura-consent-2026-10-28c"), Consent.text("dura-consent-2026-10-29")
    assert_equal old[:core][:checkbox].sub("(version 1.1)", "(version 1.2)"), new[:core][:checkbox]
    assert_equal old[:core][:terms_line].sub("(version 1.0)", "(version 1.1)"), new[:core][:terms_line]
    assert_includes new[:core][:checkbox], "Privacy Notice (version 1.2)."
    assert_equal old.merge(core: old[:core].except(:checkbox, :terms_line)), new.merge(core: new[:core].except(:checkbox, :terms_line))
  end

  test "D2: the -12-11 text differs from -29 only in the notice version the checkbox names" do
    old, new = Consent.text("dura-consent-2026-10-29"), Consent.text("dura-consent-2026-12-11")
    assert_equal old[:core][:checkbox].sub("(version 1.2)", "(version 1.3)"), new[:core][:checkbox]
    assert_includes new[:core][:checkbox], "Privacy Notice (version 1.3)."
    assert_equal old.merge(core: old[:core].except(:checkbox)), new.merge(core: new[:core].except(:checkbox))
  end

  test "Privacy 1.4: the -12-14 text differs from -12-11 only in the notice version and one coach line" do
    old, new = Consent.text("dura-consent-2026-12-11"), Consent.text("dura-consent-2026-12-14")
    assert_equal old[:core][:checkbox].sub("(version 1.3)", "(version 1.4)"), new[:core][:checkbox]
    assert_includes new[:core][:checkbox], "Privacy Notice (version 1.4)."
    line = "The coach can draft a change for you, but nothing changes unless you tap Confirm."
    assert_includes new[:ai][:body], line
    assert_equal old[:ai][:body].strip, new[:ai][:body].sub(line, "").strip
    assert_equal old.merge(core: old[:core].except(:checkbox), ai: old[:ai].except(:body)),
                 new.merge(core: new[:core].except(:checkbox), ai: new[:ai].except(:body))
  end

  test "Privacy 1.5: the -12-14b text differs from -12-14 only in the notice version and the shopping-list wording" do
    old, new = Consent.text("dura-consent-2026-12-14"), Consent.text("dura-consent-2026-12-14b")
    assert_equal old[:core][:checkbox].sub("(version 1.4)", "(version 1.5)"), new[:core][:checkbox]
    assert_includes new[:core][:checkbox], "Privacy Notice (version 1.5)."
    expected_ai = old[:ai][:body]
      .sub("balances and recent entries, but never email addresses", "balances, recent entries and shopping lists, but never email addresses")
      .sub("The coach can draft a change for you, but nothing changes", "The coach can draft a change for you, such as a spend, a bill, a budget, a reminder or items for a shopping list, but nothing changes")
    assert_equal expected_ai, new[:ai][:body]
    assert_equal old.merge(core: old[:core].except(:checkbox), ai: old[:ai].except(:body)),
                 new.merge(core: new[:core].except(:checkbox), ai: new[:ai].except(:body))
  end

  test "Privacy 1.6: the -12-20 text differs from -12-14b only in the notice version and what the AI text says is sent and drafted" do
    old, new = Consent.text("dura-consent-2026-12-14b"), Consent.text("dura-consent-2026-12-20")
    assert_equal old[:core][:checkbox].sub("(version 1.5)", "(version 1.6)"), new[:core][:checkbox]
    expected_ai = old[:ai][:body]
      .sub("first names, envelopes, balances, recent entries and shopping lists, but never email addresses",
        "first names and any of the records your household keeps in Dura, such as envelopes, balances, entries, bills, shopping lists and what you buy item by item, but never email addresses")
      .sub("a reminder or items for a shopping list, but nothing changes", "a reminder, items for a shopping list or the items a spend bought, but nothing changes")
    assert_equal expected_ai, new[:ai][:body]
    assert_equal old.merge(core: old[:core].except(:checkbox), ai: old[:ai].except(:body)),
                 new.merge(core: new[:core].except(:checkbox), ai: new[:ai].except(:body))
  end

  test "Privacy 1.7: the -12-21 text differs from -12-20 only in the notice version the checkbox names" do
    old, new = Consent.text("dura-consent-2026-12-20"), Consent.text("dura-consent-2026-12-21")
    assert_equal old[:core][:checkbox].sub("(version 1.6)", "(version 1.7)"), new[:core][:checkbox]
    assert_equal old.merge(core: old[:core].except(:checkbox)), new.merge(core: new[:core].except(:checkbox))
  end

  test "Privacy 1.8: the -12-22 text differs from -12-21 only in the notice version the checkbox names" do
    old, new = Consent.text("dura-consent-2026-12-21"), Consent.text(Consent::VERSION)
    assert_equal old[:core][:checkbox].sub("(version 1.7)", "(version 1.8)"), new[:core][:checkbox]
    assert_equal old.merge(core: old[:core].except(:checkbox)), new.merge(core: new[:core].except(:checkbox))
  end

  test "the savings group texts name the current notice, say a group can notify, and older grants still stand" do
    join = Mukando.consent_text(group_name: "Sisters circle", keeper_name: "Chipo")
    start = Mukando.consent_text(group_name: "Sisters circle", keeper_name: "Chipo", version: Mukando::GROUP_START_CONSENT_VERSION)
    [ join, start ].each do |text|
      assert_includes text["checkbox"], "Privacy Notice (version #{Consent::PRIVACY_VERSION})"
      assert_includes text["body"], "never an amount"
    end
    assert_includes Mukando::GROUP_CONSENT_VERSIONS, "dura-mukando-2026-10-29"
    assert_includes Mukando::GROUP_CONSENT_VERSIONS, "dura-mukando-start-2026-10-29"
    old = Mukando.consent_text(group_name: "Sisters circle", keeper_name: "Chipo", version: "dura-mukando-2026-10-29")
    assert_includes old["checkbox"], "Privacy Notice (version 1.2)"
  end

  test "a -12-20 user is not asked again and keeps AI" do
    @rudo.consents.create!(kind: "core", version: "dura-consent-2026-12-20", granted_at: 1.day.ago, copy_via: "email")
    @rudo.consents.create!(kind: "ai", version: "dura-consent-2026-12-20", granted_at: 1.day.ago, copy_via: "email")
    assert @rudo.core_consent?
    assert @rudo.ai_consent?
  end

  test "a -29 user is not asked again and keeps AI" do
    @rudo.consents.create!(kind: "core", version: "dura-consent-2026-10-29", granted_at: 2.days.ago, copy_via: "email")
    @rudo.consents.create!(kind: "ai", version: "dura-consent-2026-10-29", granted_at: 2.days.ago, copy_via: "email")
    assert @rudo.core_consent?
    assert @rudo.ai_consent?
    sign_in_with_household @rudo, @household
    get root_path
    assert_response :success
  end

  test "a -28c user is not asked again and keeps AI" do
    @rudo.consents.create!(kind: "core", version: "dura-consent-2026-10-28c", granted_at: 2.days.ago, copy_via: "email")
    @rudo.consents.create!(kind: "ai", version: "dura-consent-2026-10-28c", granted_at: 2.days.ago, copy_via: "email")
    assert @rudo.core_consent?
    assert @rudo.ai_consent?
    sign_in_with_household @rudo, @household
    get root_path
    assert_response :success
  end

  test "a -28b user is not sent to the consent screen and keeps AI" do
    agree_to_old_text!(@rudo)
    assert @rudo.core_consent?
    assert @rudo.ai_consent?

    sign_in_with_household @rudo, @household
    get root_path
    assert_response :success
    get coach_path
    assert_response :success

    get agreement_path
    # They see what THEY agreed to: version 1.0 and its checkbox, not today's.
    assert_select "#agreement-version", text: /\AVersion 1\.0, agreed on /
    assert_select ".consent-ref", "Reference: #{OLD}"
    assert_includes response.body, "Privacy Notice (version 1.0)."
    assert_select "#agreement-ai h2", text: /Your AI: on/

    get copy_consent_path
    assert_includes response.body, "(version #{OLD})"
    assert_includes response.body, Consent.text(OLD)[:core][:checkbox]
  end

  test "a -28b user's API token keeps working" do
    agree_to_old_text!(@rudo, ai: false)
    token = Session.issue_token!(user: @rudo, name: "cli", request: nil).token
    get api_v1_households_path, headers: { "Authorization" => "Bearer #{token}" }
    assert_response :success
  end

  test "a -28b AI yes still counts for the household AI gate (K-5) and the SQL scope agrees" do
    agree_to_old_text!(@rudo)
    agree_to_old_text!(@tendai, ai: false)
    assert AiGate.allowed?(household: @household, user: nil)
    assert_equal [ @rudo ], AiGate.consenting_members(@household).to_a
    assert_equal [ @rudo.id ], User.with_ai_consent.where(id: [ @rudo.id, @tendai.id ]).pluck(:id)
    assert_equal [ @rudo.id, @tendai.id ].sort, User.where(id: [ @rudo.id, @tendai.id ]).where(id: Consent.active_user_ids(:core)).pluck(:id).sort
  end

  test "a version that was never accepted still asks again" do
    @rudo.consents.create!(kind: "core", version: "dura-consent-2026-10-28", granted_at: Time.current)
    assert_not @rudo.core_consent?
    sign_in_as @rudo
    get root_path
    assert_redirected_to consent_path
  end

  test "a new user grants the current text and the emailed copy names the current Privacy Notice version" do
    sign_in_as @tendai
    get consent_path
    assert_includes response.body, "Privacy Notice (version #{Consent::PRIVACY_VERSION})."
    freeze_time do
      post consent_path, params: { core: "1", ai: "1" }
      assert_equal [ Consent::VERSION ], @tendai.consents.pluck(:version).uniq
      mail = ConsentsMailer.copy(@tendai, %w[core ai], Time.current)
      assert_equal "Your Dura agreement (version #{Consent::VERSION})", mail.subject
      assert_includes mail.text_part.decoded, "Privacy Notice (version #{Consent::PRIVACY_VERSION})."
    end
    assert_equal "1.1", @tendai.reload.terms_version
  end

  test "a -28b user who turns AI off and on again records the current version; the core grant stays -28b" do
    agree_to_old_text!(@rudo)
    sign_in_with_household @rudo, @household
    patch ai_consent_path, params: { enabled: "0" }
    patch ai_consent_path, params: { enabled: "1", ai: "1" }
    rows = @rudo.consents.order(:id).last(2)
    assert rows.all? { it.kind == "ai" && it.version == Consent::VERSION }
    assert rows.first.withdrawal?
    assert rows.last.grant?
    assert_equal OLD, Consent.latest_for(@rudo, :core).version
    assert @rudo.ai_consent?
  end

  test "withdrawing the core agreement records the current version" do
    agree_to_old_text!(@tendai, ai: false)
    sign_in_with_household @tendai, @household
    delete consent_path
    row = Consent.latest_for(@tendai, :core)
    assert row.withdrawal?
    assert_equal Consent::VERSION, row.version
  end
end
