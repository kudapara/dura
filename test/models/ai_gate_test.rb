require "test_helper"

# K-5 (CEO 2026-10-28) as ruled by Nick, and Legal 5.6 Q-5: who may send a
# household's records to an AI model. Checked at run time against current
# members and current consent rows.
class AiGateTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @owner = owner_of(@household)
    @partner = create_user("Rudo")
    @household.memberships.create!(user: @partner, role: "member")
  end

  test "every LLM chat in app/ goes through AiGate.chat" do
    offenders = Dir[Rails.root.join("app/**/*.rb")].reject { it.end_with?("app/models/ai_gate.rb") }
      .select { File.read(it).match?(/RubyLLM\.chat\b|RubyLLM::Chat\.new/) }
    assert_empty offenders.map { it.delete_prefix("#{Rails.root}/") }, "call RubyLLM through AiGate.chat"
  end

  test "interactive AI needs the acting person's own consent" do
    give_ai_consent!(@partner)
    assert_not AiGate.allowed?(household: @household, user: @owner), "someone else's yes doesn't cover the asker"
    assert AiGate.allowed?(household: @household, user: @partner)
  end

  test "interactive AI needs membership of the household" do
    outsider = create_user("Out", ai: true)
    assert_not AiGate.allowed?(household: @household, user: outsider)
  end

  test "household background AI runs when any one current member has AI on" do
    assert_not AiGate.allowed?(household: @household, user: nil)
    give_ai_consent!(@partner)
    assert AiGate.allowed?(household: @household, user: nil)
    assert_equal [ @partner ], AiGate.consenting_members(@household).to_a
  end

  test "former members, withdrawn and out-of-date consents and disabled accounts never count (Q-5)" do
    give_ai_consent!(@partner)
    @household.memberships.find_by!(user: @partner).destroy!
    assert_not AiGate.allowed?(household: @household, user: nil), "a former member's consent must not carry AI on"

    give_ai_consent!(@owner)
    assert AiGate.allowed?(household: @household, user: nil)
    Consents::Withdraw.call(user: @owner, kind: :ai)
    assert_not AiGate.allowed?(household: @household, user: nil), "withdrawn"

    other = create_household(name: "Other")
    stale = owner_of(other)
    stale.consents.create!(kind: "ai", version: "dura-consent-2026-10-28", granted_at: Time.current)
    assert_not AiGate.allowed?(household: other, user: nil), "a yes to an older text is not a yes to this one"

    disabled = owner_of(create_household(name: "Third"))
    give_ai_consent!(disabled)
    disabled.update_column(:disabled_at, Time.current)
    assert_not AiGate.allowed?(household: disabled.households.first, user: nil)
  end

  test "AI consent counts only on top of the core consent" do
    user = create_user("Core", consent: false)
    user.consents.create!(kind: "ai", version: Consent::VERSION, granted_at: Time.current)
    assert_not user.ai_consent?
    assert_not User.with_ai_consent.exists?(id: user.id)
  end

  test "a pending invitee never counts" do
    @household.invitations.create!(email: "invitee@example.test", invited_by: @owner)
    assert_not AiGate.allowed?(household: @household, user: nil)
  end

  test "a pocket follows its owner's consent only" do
    pocket = Users::Pocket.find_or_create_for(@owner, like: @household)
    give_ai_consent!(@partner)
    assert_not AiGate.allowed?(household: pocket, user: nil)
    assert_not AiGate.allowed?(household: pocket, user: @owner)
    give_ai_consent!(@owner)
    assert AiGate.allowed?(household: pocket, user: nil)
    assert AiGate.allowed?(household: pocket, user: @owner)
  end

  test "AiGate.chat refuses without calling RubyLLM when the rule says no" do
    calls = 0
    original = RubyLLM.method(:chat)
    RubyLLM.define_singleton_method(:chat) { |**| calls += 1 }
    assert_raises(AiGate::Off) { AiGate.chat(household: @household, user: @owner, model: "x") }
    assert_raises(AiGate::Off) { AiGate.chat(household: @household, user: nil, model: "x") }
    assert_equal 0, calls
  ensure
    RubyLLM.define_singleton_method(:chat, original)
  end

  test "every chat is capped so OpenRouter doesn't price it at the model's output ceiling" do
    give_ai_consent!(@owner)
    fake = Class.new do
      attr_reader :cap
      def with_max_output_tokens(value) = (@cap = value; self)
    end.new
    original = RubyLLM.method(:chat)
    RubyLLM.define_singleton_method(:chat) { |**| fake }

    AiGate.chat(household: @household, user: @owner, model: "x")
    assert_equal AiGate::DEFAULT_MAX_OUTPUT_TOKENS, fake.cap, "no max_tokens makes the request's maximum cost the full output ceiling"

    AiGate.chat(household: @household, user: @owner, model: "x", max_output_tokens: 100)
    assert_equal 100, fake.cap, "a caller's own cap wins"
  ensure
    RubyLLM.define_singleton_method(:chat, original)
  end
end
