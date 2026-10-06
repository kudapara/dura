class ReceiptScan < ApplicationRecord
  SOURCES = %w[camera coach email].freeze
  STATUSES = %w[reading ready failed confirmed discarded].freeze
  OPEN_STATUSES = %w[reading ready failed].freeze
  MAX_BYTES = 10.megabytes
  DAILY_LIMIT = 40

  belongs_to :household
  belongs_to :user
  has_many :items, -> { order(:position, :id) }, class_name: "ReceiptScanItem", dependent: :delete_all, inverse_of: :receipt_scan
  has_many :spends, dependent: :nullify

  # The photo, screenshot or PDF that was read. Private like entry receipts:
  # only served through ReceiptScansController#image (tenancy-checked, 5 min URL).
  has_one_attached :image do |a|
    a.variant :full, resize_to_limit: [ 1600, 1600 ]
  end

  encrypts :email_text

  validates :source, inclusion: { in: SOURCES }
  validates :status, inclusion: { in: STATUSES }
  validate :image_or_text_present
  validate :image_is_readable

  scope :to_check, -> { where(status: OPEN_STATUSES) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  def reading? = status == "reading"
  def ready? = status == "ready"
  def failed? = status == "failed"
  def confirmed? = status == "confirmed"
  def discarded? = status == "discarded"
  def open? = OPEN_STATUSES.include?(status)

  def pdf? = image.attached? && image.blob.content_type == "application/pdf"
  def photo? = image.attached? && image.blob.content_type.to_s.start_with?("image/")

  def items_total_cents = items.sum(&:amount_cents)

  # Sums per envelope for the lines that will be recorded (skipped lines,
  # with no envelope, are left out).
  def allocation
    items.select(&:envelope_id).group_by(&:envelope_id).transform_values { |rows| rows.sum(&:amount_cents) }
  end

  def title
    merchant.presence || "Receipt"
  end

  def self.limit_reached?(household)
    household.receipt_scans.where(created_at: 1.day.ago..).count >= DAILY_LIMIT
  end

  private
    def image_or_text_present
      errors.add(:image, "is missing") unless image.attached? || email_text.present?
    end

    def image_is_readable
      return unless image.attached?
      type = image.blob.content_type.to_s
      errors.add(:image, "must be a photo or a PDF") unless type.start_with?("image/") || type == "application/pdf"
      errors.add(:image, "must be smaller than 10 MB") if image.blob.byte_size > MAX_BYTES
    end
end
