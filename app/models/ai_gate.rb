# Who may send a household's records to an AI model (Legal 5.2/5.6, CEO K-5,
# Nick's ruling 2026-10-28). Checked at every LLM call site, at run time,
# against current memberships and current consent rows, never a cached flag:
#
#   interactive  the coach chat, a receipt the person uploaded (camera, coach),
#                a receipt on a spend they recorded: the ACTING user's own
#                active AI consent.
#   background   the weekly check-in, emailed receipts: at least one CURRENT
#                member of the household has an active AI consent. Former
#                members, withdrawn or out-of-date consents and pending
#                invitees never count (Q-5).
#   pocket       a private pocket follows its owner's consent only, whoever
#                is acting.
#
# AiGate.chat is the only way the app builds a RubyLLM chat
# (test/models/ai_gate_test.rb fails on any other RubyLLM.chat call in app/).
module AiGate
  OFF_MESSAGE = "Switched off: AI isn't turned on for you.".freeze

  # OpenRouter prices a request at the model's full output ceiling when the
  # payload carries no max_tokens, so a thin credit balance rejects even a
  # cheap receipt read ("This request's maximum cost exceeds your available
  # credits"). Every chat gets an output cap unless its caller sets one.
  DEFAULT_MAX_OUTPUT_TOKENS = 8192

  # Raised by AiGate.chat when the rule says no. Call sites check allowed?
  # first and show OFF_MESSAGE; this is the backstop, so a missed check fails
  # loudly instead of sending data.
  class Off < StandardError; end

  module_function

  # user: the person acting (interactive), or nil for household background work.
  def allowed?(household:, user:)
    return false unless household
    return pocket_allowed?(household) if household.pocket?
    user ? interactive_allowed?(household, user) : background_allowed?(household)
  end

  def chat(household:, user:, max_output_tokens: nil, **options)
    unless allowed?(household: household, user: user)
      Rails.logger.info({ event: "ai.blocked", household_id: household&.id, user_id: user&.id,
        mode: user ? "interactive" : "background" }.to_json)
      raise Off, OFF_MESSAGE
    end
    RubyLLM.chat(**options).with_max_output_tokens(max_output_tokens || DEFAULT_MAX_OUTPUT_TOKENS)
  end

  # Current members whose AI consent switches background AI on for this
  # household (for "AI is on, turned on by ..." in slice 2, Q-1).
  def consenting_members(household)
    scope = household.pocket? ? User.where(id: household.pocket_owner_id) : household.users
    scope.merge(User.with_ai_consent).order(:id)
  end

  def interactive_allowed?(household, user)
    user.ai_consent? && !user.disabled? && household.memberships.exists?(user_id: user.id)
  end

  def background_allowed?(household)
    household.users.merge(User.with_ai_consent).exists?
  end

  def pocket_allowed?(household)
    User.with_ai_consent.exists?(id: household.pocket_owner_id)
  end
end
