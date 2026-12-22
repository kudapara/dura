# Written consent (Legal D-1, CDPA s11). Two kinds:
#
#   core  required to use Dura at all: storing a person's money records and
#         household details. Asked after sign-up, and from existing users at
#         their next sign-in, before the table loads (K-4).
#   ai    optional and separate: the coach, the weekly check-in and receipt
#         reading. Who it covers is AiGate's job (K-5).
#
# Append-only: every grant or withdrawal is a new row (a DB trigger refuses
# UPDATE), so the table is the audit trail. A person's current answer for a
# kind is their latest row; it counts only if it is a grant of an ACCEPTED
# version (the current one, plus older ones Legal has said stay valid).
#
# Writes go through Consents::Grant and Consents::Withdraw only.
class Consent < ApplicationRecord
  # The consent text version that new grants and withdrawals record. Legal
  # owns the wording; bump this (and add the matching
  # config/consent/<version>.yml) whenever 5.1 or 5.2 changes.
  VERSION = "dura-consent-2026-12-22".freeze
  # Grants of these versions still count as a yes. Legal 4.13 C: -28c only
  # renamed the notice version in the 5.1 checkbox. Legal mukando rulings
  # section 6: -29 only names Privacy 1.2 and Terms 1.1 (savings groups get
  # their own consent at join). Legal D2 (2026-12-11): -12-11 only names
  # Privacy 1.3 (bills, reminders, push, the calendar link), a non-material
  # new-feature change. Legal (2026-12-14): -12-14 only names Privacy 1.4 (the
  # coach drafts changes you confirm), likewise non-material, so every older
  # grant, core AND ai, stays valid and nobody is asked again. Legal
  # (2026-12-14, same day): -12-14b names Privacy 1.5 (shopping lists in the
  # coach's notice and consent text), again non-material: no re-consent.
  # Kuda (2026-12-20): -12-20 names Privacy 1.6 (the coach may use any
  # household record, and what the household buys item by item). Older grants
  # are kept valid like the versions before; Legal has not yet ruled on
  # whether this wider AI wording is material.
  # Kuda (2026-12-21): -12-21 only names Privacy 1.7 (the notifications inbox
  # and the wider set of things Dura can push), a new-feature change like 1.3.
  # Older grants stay valid: Legal ruled 1.7 non-material on 2026-12-21 (t_683f0b2d).
  # Kuda (2026-12-22): -12-22 only names Privacy 1.8 (more notifications:
  # dates, savings groups, the coach, account and security notices). Older
  # grants are kept valid on the same reasoning; Legal has not yet reviewed 1.8.
  # Dropping an old version from this list asks everyone who agreed to it
  # again; only Legal decides that.
  ACCEPTED_VERSIONS = [ VERSION, "dura-consent-2026-12-21", "dura-consent-2026-12-20", "dura-consent-2026-12-14b", "dura-consent-2026-12-14", "dura-consent-2026-12-11", "dura-consent-2026-10-29", "dura-consent-2026-10-28c", "dura-consent-2026-10-28b" ].freeze
  # What people see ("Version 1.1"). The raw id stays in the records, the
  # download and the small reference text.
  VERSION_NAMES = {
    "dura-consent-2026-12-22" => "1.8",
    "dura-consent-2026-12-21" => "1.7",
    "dura-consent-2026-12-20" => "1.6",
    "dura-consent-2026-12-14b" => "1.5",
    "dura-consent-2026-12-14" => "1.4",
    "dura-consent-2026-12-11" => "1.3",
    "dura-consent-2026-10-29" => "1.2",
    "dura-consent-2026-10-28c" => "1.1",
    "dura-consent-2026-10-28b" => "1.0"
  }.freeze
  VERSION_NAME = VERSION_NAMES.fetch(VERSION)
  # The Terms of Use, accepted with the same button (users.terms_version).
  TERMS_VERSION = "1.1".freeze
  # The Privacy Notice the current consent text names in its 5.1 checkbox.
  PRIVACY_VERSION = "1.8".freeze

  KINDS = %w[core ai].freeze
  COPY_VIA = %w[email screen].freeze

  belongs_to :user

  validates :kind, inclusion: { in: KINDS }
  validates :version, presence: true
  validates :copy_via, inclusion: { in: COPY_VIA }, allow_nil: true
  validate :exactly_one_event

  scope :core, -> { where(kind: "core") }
  scope :ai, -> { where(kind: "ai") }

  # Never changed once written (the trigger is the backstop).
  def readonly? = persisted?

  def grant? = granted_at.present?
  def withdrawal? = withdrawn_at.present?
  # A version whose grants still count (the current one or an accepted older one).
  def current_version? = ACCEPTED_VERSIONS.include?(version)
  # This row, as someone's latest, means "yes, to a text still in force".
  def active? = grant? && current_version?

  # The latest row per user for a kind, as a relation of consents.
  def self.latest(kind)
    inner = unscoped.where(kind: kind.to_s)
      .select("DISTINCT ON (consents.user_id) consents.*")
      .order("consents.user_id, consents.id DESC")
    unscoped.from(inner, :consents)
  end

  # Ids of users whose current answer for this kind is yes. A subquery, so it
  # is evaluated by the database at the moment it is used (no cached flags).
  def self.active_user_ids(kind)
    latest(kind).where.not(granted_at: nil).where(version: ACCEPTED_VERSIONS).select(:user_id)
  end

  # The person's latest row for this kind, or nil.
  def self.latest_for(user, kind)
    where(user_id: user.id, kind: kind.to_s).order(id: :desc).first
  end

  def self.active?(user, kind)
    return false unless user&.persisted?
    latest_for(user, kind)&.active? || false
  end

  # "1.1" for a known version; anything else shows its raw id.
  def self.version_name(version) = VERSION_NAMES.fetch(version.to_s, version.to_s)

  # The exact wording for a version, from config/consent/<version>.yml.
  def self.text(version = VERSION)
    @texts ||= {}
    @texts[version] ||= begin
      path = Rails.root.join("config/consent", "#{File.basename(version.to_s)}.yml")
      raise ArgumentError, "no consent text for #{version}" unless path.exist?
      YAML.safe_load_file(path).deep_symbolize_keys.freeze
    end
  end

  private
    def exactly_one_event
      errors.add(:base, "is a grant or a withdrawal, not both") if granted_at.present? == withdrawn_at.present?
    end
end
