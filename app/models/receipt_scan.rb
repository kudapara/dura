class ReceiptScan < ApplicationRecord
  SOURCES = %w[camera coach email].freeze
  STATUSES = %w[reading ready failed confirmed discarded].freeze
  OPEN_STATUSES = %w[reading ready failed].freeze
  MAX_BYTES = Receipts::Media::MAX_BYTES
  MAX_PAGES = Receipts::Media::MAX_PAGES
  DAILY_LIMIT = 40

  belongs_to :household
  belongs_to :user
  has_many :items, -> { order(:position, :id) }, class_name: "ReceiptScanItem", dependent: :delete_all, inverse_of: :receipt_scan
  has_many :spends, dependent: :nullify

  # The photos, screenshots or PDF pages of one receipt, read together as one.
  # Private like entry receipts: only served through
  # ReceiptScansController#image (tenancy-checked, 5 min URL).
  has_many_attached :pages do |a|
    a.variant :full, resize_to_limit: [ 1600, 1600 ], format: :webp, saver: { strip: true, quality: 85 }
  end

  encrypts :email_text

  validates :source, inclusion: { in: SOURCES }
  validates :status, inclusion: { in: STATUSES }
  validate :image_or_text_present
  validate { Receipts::Media.validate(self, :pages, max: MAX_PAGES) }

  scope :to_check, -> { where(status: OPEN_STATUSES) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  def reading? = status == "reading"
  def ready? = status == "ready"
  def failed? = status == "failed"
  def confirmed? = status == "confirmed"
  def discarded? = status == "discarded"
  def open? = OPEN_STATUSES.include?(status)

  def readable? = pages.attached? || email_text.present?
  def page_count = pages.size

  def items_total_cents = items.sum(&:amount_cents)

  # Sums per envelope for the lines that will be recorded (skipped lines,
  # with no envelope, are left out).
  def allocation
    items.select(&:envelope_id).group_by(&:envelope_id).transform_values { |rows| rows.sum(&:amount_cents) }
  end

  def title
    merchant.presence || "Receipt"
  end

  # A multi-page receipt is one scan, so it counts once.
  def self.left_today(household)
    [ DAILY_LIMIT - household.receipt_scans.where(created_at: 1.day.ago..).count, 0 ].max
  end

  def self.limit_reached?(household, adding: 1)
    left_today(household) < adding
  end

  def self.limit_message(household, adding: 1)
    left = left_today(household)
    if left.zero? || adding == 1
      "That's #{DAILY_LIMIT} receipts today. Try again tomorrow."
    else
      "You can read #{left} more #{"receipt".pluralize(left)} today. Upload #{left} now and the rest tomorrow."
    end
  end

  private
    def image_or_text_present
      errors.add(:pages, "are missing") unless readable?
    end
end
