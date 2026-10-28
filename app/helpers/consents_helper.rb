# Consent screen and AI status copy (Legal 5.1, 5.2, 5.4 and 5.6 Q-1/Q-2/Q-4).
# The wording of the agreement itself comes from config/consent/<version>.yml
# (Consent.text); only the status lines around it live here.
module ConsentsHelper
  # A consent text body as paragraphs, with "• " lines as a real list, so
  # screen readers announce the bullets. The words are unchanged (Q-3).
  def consent_body(text)
    safe_join(text.split("\n\n").map do |block|
      lines = block.split("\n")
      bullets, prose = lines.partition { it.start_with?("• ") }
      parts = []
      parts << tag.p(safe_join(prose, tag.br)) if prose.any?
      parts << tag.ul(safe_join(bullets.map { tag.li(it.delete_prefix("• ")) }), class: "consent-list") if bullets.any?
      safe_join(parts)
    end)
  end

  # "Read the Terms of Use and the Privacy Notice." with the two names linked.
  def consent_links(line)
    safe_join(line.split(/(Terms of Use|Privacy Notice)/).map do |part|
      case part
      when "Terms of Use" then link_to(part, terms_path, target: "_blank", rel: "noopener")
      when "Privacy Notice" then link_to(part, privacy_path, target: "_blank", rel: "noopener")
      else part
      end
    end)
  end

  def agreed_on(consent)
    consent.granted_at.utc.strftime("%-d %B %Y at %H:%M UTC")
  end

  # "1.0" for the current text; an older row shows its raw id.
  def consent_version_name(version)
    version == Consent::VERSION ? Consent::VERSION_NAME : version
  end

  # "Read the text": looks like a link with a chevron, opens the agreed text.
  def consent_read_summary
    tag.summary(safe_join([ tag.span("Read the text"), icon("caret-down", css: "chev") ]))
  end

  # Under a disabled consent button; hidden once its box is ticked.
  def consent_hint(text = "Tick the box above to continue.")
    tag.p(text, class: "small consent-hint", data: { consent_target: "hint" })
  end

  # Your AI is off, but someone else's yes still sends this household's records
  # (5.2: the weekly check-in and emailed receipts use AI for every household).
  def ai_still_sent_line(household, names)
    "Your entries in #{household.name} are still sent for the weekly check-in and emailed receipts, " \
      "because #{names.to_sentence} turned AI on there."
  end

  # First names of the CURRENT members whose consent has AI on for this
  # household (AiGate's rule, evaluated now; Q-5).
  def ai_first_names(household, except: nil)
    scope = AiGate.consenting_members(household)
    scope = scope.where.not(id: except.id) if except
    scope.map(&:display_name)
  end

  def household_ai_on?(household) = AiGate.consenting_members(household).exists?

  # Q-1: "AI is on for this household. Turned on by Rudo and Tendai." or
  # "AI is off for this household." A pocket only follows its owner.
  def household_ai_status(household)
    names = ai_first_names(household)
    if household.pocket?
      names.any? ? "AI is on for your private pocket." : "AI is off for your private pocket."
    elsif names.any?
      "AI is on for this household. Turned on by #{names.to_sentence}."
    else
      "AI is off for this household."
    end
  end

  # Q-4: shown on the invitation and join-code screens before someone joins.
  # Nil when AI is off there (nothing to warn about).
  def join_ai_notice(household)
    names = ai_first_names(household)
    return if names.empty?
    "AI is on in this household (turned on by #{names.to_sentence}). " \
      "Its weekly check-in and emailed receipts are read by AI, including entries you make."
  end
end
