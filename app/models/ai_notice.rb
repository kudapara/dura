# Legal 5.6 Q-6 (Nick's ruling: in-app notice only, no email). When another
# current member turns AI on for a household, everyone else there sees
# "Rudo turned on AI for <household>" the next time they open it, until they
# dismiss it. Joining a household where AI is already on doesn't raise it:
# the join screens said so (Q-4).
#
# AI counts as "turned on in this household" for a member from the later of
# their AI grant and their joining, so it works for people who join with AI
# already on for themselves. Evaluated from current rows on every call (Q-5).
module AiNotice
  module_function

  # First names to announce to this membership's person, oldest first.
  def names_for(membership)
    household = membership.household
    return [] if household.pocket? || household.demo?

    since = membership.ai_notice_seen_at || membership.created_at
    household.memberships.where.not(user_id: membership.user_id)
      .where(user_id: User.with_ai_consent.select(:id)).includes(:user).order(:id)
      .select { |other| [ Consent.latest_for(other.user, :ai).granted_at, other.created_at ].max > since }
      .map { it.user.display_name }
  end

  def dismiss!(membership, now: Time.current)
    membership.update!(ai_notice_seen_at: now)
  end
end
