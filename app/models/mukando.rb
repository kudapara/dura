# Mukando: a savings group across households (tmp/BRIEF.md K1–K5, M1–M16;
# tmp/BRIEF-mukando-model.md). A group keeps its own book: nothing here reads
# or writes a household, an envelope, a pocket or the household ledger (M1).
#
# Texts below are the legal memo's wording (T-2, T-4, D-3 + X-2). They are
# placeholders until Harvey's H2 delivers the final text; S5 swaps them in
# and bumps the versions.
module Mukando
  def self.table_name_prefix = "mukando_"

  # The message people see when a mukando action is refused.
  class Error < StandardError; end

  # M9 / D-3 + X-2: the group-specific consent a person ticks to join.
  GROUP_CONSENT_VERSION = "mukando-group-2026-10-29-memo".freeze
  def self.group_consent_text(group_name)
    "Members of #{group_name} will see your contributions, loans, repayments, payout turn and any money " \
      "you hold for the group, including members who live outside Zimbabwe."
  end

  # M13 / T-4: the keeper's closed-circle checkbox at group creation.
  CLOSED_CIRCLE_VERSION = "mukando-closed-circle-2026-10-29-memo".freeze
  CLOSED_CIRCLE_TEXT = "This group is only for people I've invited. Members contribute their own money and only " \
    "members borrow from it. I won't use it to collect money from, or lend to, the public.".freeze

  # M13 / T-2: the footer on every mukando screen.
  FOOTER = "Dura only keeps your group's records. Your money stays with your members — Dura never holds or moves it.".freeze
end
