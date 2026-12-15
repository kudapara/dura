# A change (or several, all-or-nothing) the coach drafted for the person who
# asked, waiting for their OK (PRD §8.7). The model only ever fills `lines`
# through Coach::Proposals types; confirm! is the one place they are applied,
# through the normal services, as the confirming user, exactly once.
class CoachProposal < ApplicationRecord
  STATUSES = %w[pending confirmed dismissed expired failed].freeze

  belongs_to :household
  belongs_to :user
  belongs_to :coach_message

  # The payload can hold a note, so it is encrypted like entry notes.
  serialize :lines, coder: JSON
  encrypts :lines

  validates :status, inclusion: { in: STATUSES }
  validates :lines, presence: true
  validate :lines_are_valid, on: :create

  before_validation(on: :create) { self.expires_at ||= Coach::Proposals::TTL.from_now }

  scope :pending, -> { where(status: "pending") }

  # Typed line objects, bound to this proposal's household and asker.
  def changes
    @changes ||= Array(lines).map { Coach::Proposals.load(it, household: household, user: user) }
  end

  def pending? = status == "pending"
  def confirmed? = status == "confirmed"
  # A pending card past its time reads as expired before anyone taps it.
  def expired? = status == "expired" || (pending? && expires_at <= Time.current)
  def open? = pending? && !expired?

  # Idempotent: the row lock serialises double taps, and only a pending,
  # unexpired card does anything. Every line is validated again against the
  # household as it is now, then applied in one transaction: one failure
  # rolls them all back and leaves its message on the card.
  def confirm!
    with_lock do
      return self unless pending?
      return tap { update!(status: "expired", decided_at: Time.current) } if expired?

      @changes = nil
      if (invalid = changes.find(&:invalid?))
        return fail_with(invalid.errors.full_messages.to_sentence)
      end

      results = self.class.transaction(requires_new: true) { changes.map(&:apply!) }
      update!(status: "confirmed", results: results, decided_at: Time.current, error: nil)
    rescue Ledger::Error, Coach::Proposals::Failed => e
      fail_with(e.message)
    rescue ActiveRecord::RecordInvalid => e
      fail_with(e.record.errors.full_messages.to_sentence)
    rescue ActiveRecord::RecordNotFound
      fail_with("Something on this card isn't on the table any more.")
    end
    self
  end

  def dismiss!
    with_lock do
      next unless pending?
      update!(status: expired? ? "expired" : "dismissed", decided_at: Time.current)
    end
    self
  end

  # One line for the model's history, so a later question knows what happened.
  def history_note
    what = changes.map(&:summary).join("; ")
    state = { "pending" => expired? ? "expired" : "waiting for their OK", "confirmed" => "confirmed and done",
              "dismissed" => "they said not now", "expired" => "expired", "failed" => "failed: #{error}" }[status]
    "[Drafted for their OK: #{what}. Status: #{state}.]"
  rescue StandardError
    "[Drafted a change for their OK. Status: #{status}.]"
  end

  private
    def fail_with(message)
      update!(status: "failed", error: message.to_s.truncate(250), decided_at: Time.current)
      self
    end

    def lines_are_valid
      errors.add(:lines, "hold at most #{Coach::Proposals::MAX_LINES} changes") if Array(lines).size > Coach::Proposals::MAX_LINES
      return errors.add(:user, "must be a member of the household") unless household&.memberships&.exists?(user_id: user_id)
      changes.each do |change|
        errors.add(:lines, change.errors.full_messages.to_sentence) if change.invalid?
      end
    end
end
