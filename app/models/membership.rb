class Membership < ApplicationRecord
  ROLES = %w[owner member].freeze

  belongs_to :household
  belongs_to :user

  validates :role, inclusion: { in: ROLES }
  validates :user_id, uniqueness: { scope: :household_id }

  scope :owners, -> { where(role: "owner") }

  def owner? = role == "owner"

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
