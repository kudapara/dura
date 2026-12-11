class Membership < ApplicationRecord
  ROLES = %w[owner member].freeze

  belongs_to :household
  belongs_to :user

  validates :role, inclusion: { in: ROLES }
  validates :user_id, uniqueness: { scope: :household_id }
  validate :pocket_stays_private

  # A private pocket has exactly one member: its owner. This is the last line
  # behind every path that adds people (invitations, join codes, transfers).
  private def pocket_stays_private
    return unless household&.pocket?
    errors.add(:household, "is private") if user_id != household.pocket_owner_id || role != "owner"
  end

  scope :owners, -> { where(role: "owner") }

  def owner? = role == "owner"

  # The private calendar feed: a signed token per membership, no secret
  # stored. Revoking stamps calendar_feed_revoked_at (the token embeds it, so
  # every old URL stops working) and rotating makes a new token.
  generates_token_for :calendar_feed do
    [ calendar_feed_token, calendar_feed_revoked_at&.to_f ]
  end

  def calendar_feed_active? = calendar_feed_token.present? && calendar_feed_revoked_at.nil?

  def ensure_calendar_feed_token!
    regenerate_calendar_feed_token! if calendar_feed_token.blank?
    self
  end

  def regenerate_calendar_feed_token!
    update!(calendar_feed_token: SecureRandom.urlsafe_base64(18), calendar_feed_revoked_at: nil)
  end

  def revoke_calendar_feed!
    update!(calendar_feed_revoked_at: Time.current) if calendar_feed_token.present?
  end

  def calendar_feed_token_param = generate_token_for(:calendar_feed)

  def self.find_by_calendar_feed_token(token)
    find_by_token_for(:calendar_feed, token.to_s)
  end

  # Private forwarding address for receipts: receipts+<token>@<RECEIPTS_DOMAIN>.
  # The token is the secret; regenerating it retires the old address.
  def receipt_email_address
    regenerate_receipt_email_token! if receipt_email_token.blank?
    "#{Receipts::Inbox.local_part}+#{receipt_email_token}@#{Receipts::Inbox.domain}"
  end

  def regenerate_receipt_email_token!
    update!(receipt_email_token: SecureRandom.alphanumeric(20).downcase)
  end
end
