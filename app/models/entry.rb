class Entry < ApplicationRecord
  KINDS = %w[cash_in spend move settle adjustment loan write_off exchange investment].freeze
  # Kinds whose memo can be corrected in place: they have no amount to revise,
  # so unlike a spend they are never reversed just to fix a note.
  NOTE_EDITABLE_KINDS = %w[move settle write_off].freeze
  # "loans": the other side of a personal loan crossing between a household
  # and a pocket (tmp/BRIEF-ledger.md). Neither income nor a spend.
  # "exchange": the changer on the other side of a currency exchange; it
  # nets to zero in each currency of the entry (multi-currency design D3).
  # "investments": what a payment put toward an investment (a stand, a car).
  # It has left the envelopes but bought something, so it is not an expense;
  # the payment's extra costs are (Investments::Pay).
  EXTERNAL_ACCOUNTS = %w[income expense exchange_cost adjustment loans exchange investments].freeze

  belongs_to :household
  belongs_to :created_by, class_name: "User"
  # Whose money it was, when one member records another's contribution to a
  # goal (Goals::Contributions). Outside the ledger's meaning: nil means the
  # member who recorded it.
  belongs_to :attributed_to, class_name: "User", optional: true
  belongs_to :reversed_entry, class_name: "Entry", optional: true
  has_one :reversal, class_name: "Entry", foreign_key: :reversed_entry_id
  has_many :postings, dependent: :delete_all, inverse_of: :entry
  has_one :cash_in, dependent: :delete
  has_one :received_expected_income, class_name: "ExpectedIncomeOccurrence", foreign_key: :received_entry_id, dependent: :nullify
  has_one :spend, dependent: :delete
  has_one :write_off, dependent: :delete
  has_one :exchange, dependent: :delete
  has_one :investment_payment, dependent: :destroy, inverse_of: :entry
  has_one :cash_count
  has_many :purchase_lines, dependent: :delete_all
  has_many :note_edits, class_name: "EntryNoteEdit", dependent: :delete_all

  # Receipt photos and PDFs of a spend (several: a long slip in parts, front
  # and back). Only served through ReceiptsController. Variants are WebP with
  # metadata stripped (no EXIF location), which also makes HEIC viewable.
  has_many_attached :receipts do |a|
    a.variant :thumb, resize_to_fill: [ 120, 120 ], format: :webp, saver: { strip: true }
    a.variant :full, resize_to_limit: [ 1600, 1600 ], format: :webp, saver: { strip: true, quality: 85 }
  end

  encrypts :note

  validates :kind, inclusion: { in: KINDS }
  validates :occurred_at, presence: true
  validates :note, length: { maximum: 500 }
  validate :postings_balance
  validate { Receipts::Media.validate(self, :receipts) }

  # Visible in the default activity list: not undone and not an undo.
  scope :live, -> { where(voided_at: nil, reversed_entry_id: nil) }
  scope :not_voided, -> { where(voided_at: nil) }
  scope :newest_first, -> { order(occurred_at: :desc, id: :desc) }

  def voided? = voided_at.present?
  def reversal? = reversed_entry_id.present?
  def reversible? = !voided? && !reversal?
  def note_editable? = reversible? && NOTE_EDITABLE_KINDS.include?(kind)

  def amount_for(envelope)
    postings.select { |p| p.account_type == "Envelope" && p.account_id == envelope.id.to_s }.sum(&:amount_cents)
  end

  # The member this entry's money counts for.
  def attributed_user_id = attributed_to_id || created_by_id

  # Receipts can be added or removed by anyone in the household while the
  # spend could still be edited (the same rule as the pencil).
  def receipts_editable? = kind == "spend" && reversible?

  def envelope_postings
    postings.select { |p| p.account_type == "Envelope" }
  end

  def currency_codes = postings.map(&:currency_code).uniq

  private
    def postings_balance
      return if postings.empty?
      # D5 / R3: per currency, so an exchange balances in each of its two.
      unless postings.group_by(&:currency_code).values.all? { |ps| ps.sum(&:amount_cents).zero? }
        errors.add(:postings, "must sum to zero")
      end
      errors.add(:postings, "must belong to the entry's household") if postings.any? { |p| p.household_id != household_id }
    end
end
