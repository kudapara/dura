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
# kind is their latest row; it counts only if it is a grant of the CURRENT
# version, so changing the text (a new VERSION) asks everyone again.
#
# Writes go through Consents::Grant and Consents::Withdraw only.
class Consent < ApplicationRecord
  # The consent text version. Legal owns the wording; bump this (and add the
  # matching config/consent/<version>.yml) whenever 5.1 or 5.2 changes.
  VERSION = "dura-consent-2026-10-28b".freeze
  # What people see ("Version 1.0"). The raw VERSION id stays in the records,
  # the download and small reference text. Bump both together.
  VERSION_NAME = "1.0".freeze
  # The Terms of Use and Privacy Notice accepted with the same button.
  TERMS_VERSION = "1.0".freeze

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
  def current_version? = version == VERSION
  # This row, as someone's latest, means "yes, to the text in force now".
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
    latest(kind).where.not(granted_at: nil).where(version: VERSION).select(:user_id)
  end

  # The person's latest row for this kind, or nil.
  def self.latest_for(user, kind)
    where(user_id: user.id, kind: kind.to_s).order(id: :desc).first
  end

  def self.active?(user, kind)
    return false unless user&.persisted?
    latest_for(user, kind)&.active? || false
  end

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
