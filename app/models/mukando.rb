# Mukando: a savings group across households (tmp/BRIEF.md K1–K5, M1–M18;
# tmp/BRIEF-mukando-model.md). A group keeps its own book: nothing here reads
# or writes a household, an envelope, a pocket or the household ledger (M1).
#
# Legal texts: the join consent is Legal's paste-exact file
# config/consent/dura-mukando-2026-10-29.yml (C-5, rulings 5.3), the start
# consent config/consent/dura-mukando-start-2026-10-29.yml (rulings 5.3A).
# The T-2 footer and T-4 / T-5 checkbox words (rulings 5.5) are on the
# screens; only their version ids live here.
module Mukando
  def self.table_name_prefix = "mukando_"

  # T-2 (Legal rulings 5.5), word for word: on every mukando screen (with
  # "Terms" linked) and in every mukando API answer (meta.records_only).
  RECORDS_ONLY = "Dura only keeps your group's records. Your money stays with your members: Dura never holds or moves it.".freeze

  # One date style in every mukando text: "5 Nov 2026".
  def self.format_date(date) = I18n.l(date.to_date, format: "%-d %b %Y")

  # The message people see when a mukando action is refused.
  class Error < StandardError; end

  # C-5 / M9: the join consent, recorded per member with time and IP.
  GROUP_CONSENT_VERSION = "dura-mukando-2026-12-22".freeze
  # Rulings 5.3A: the person who starts a group (its first keeper) agrees to
  # her own text, so the stored id names the words she saw (3.6).
  GROUP_START_CONSENT_VERSION = "dura-mukando-start-2026-12-22".freeze
  # -12-22 names Privacy Notice 1.8 and says the group can notify its members.
  # Members who agreed to the 2026-10-29 texts are not asked again and start at
  # "needs_me" (Legal, 2026-12-22, kanban t_dd422bc3).
  GROUP_CONSENT_VERSIONS = [ GROUP_CONSENT_VERSION, GROUP_START_CONSENT_VERSION,
                             "dura-mukando-2026-10-29", "dura-mukando-start-2026-10-29" ].freeze
  # C-2 / T-5: the keeper's acknowledgement of a loan charge at cycle start.
  LOAN_CHARGE_ACK_VERSION = "dura-mukando-2026-10-29".freeze

  # The join consent's words for a version, from config/consent (a copy is
  # available to the member any time, C-5). %{group} and %{keeper} filled in.
  def self.consent_text(group_name:, keeper_name:, version: GROUP_CONSENT_VERSION)
    path = Rails.root.join("config/consent", "#{File.basename(version.to_s)}.yml")
    raise ArgumentError, "no consent text for #{version}" unless path.exist?
    YAML.safe_load_file(path).fetch("mukando").transform_values { format(it, group: group_name, keeper: keeper_name) }
  end
end
