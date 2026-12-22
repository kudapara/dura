class Membership < ApplicationRecord
  ROLES = %w[owner member].freeze

  belongs_to :household
  belongs_to :user

  SCOPES = %w[mine all].freeze
  # What this household may push to this person: everything, only what needs
  # them (a request, a receipt to check), or nothing. The inbox is unaffected.
  include NotificationLevel
  NOTIFICATION_LEVELS = NotificationLevel::LEVELS

  validates :role, inclusion: { in: ROLES }
  validates :user_id, uniqueness: { scope: :household_id }
  validates :bill_reminder_scope, :calendar_scope, inclusion: { in: SCOPES }
  validates :member_filter, format: { with: /\A(all|mine|\d+)\z/ }
  validate :pocket_stays_private

  # Someone who leaves (or is removed) stops being anyone's envelope keeper
  # or anyone's bill share. Bills with nobody named left go back to everyone;
  # a custom split that lost a share becomes equal between who is left, so
  # its shares never stop adding up. Other members' filters on them reset.
  before_destroy :release_per_person_labels
  # Someone joining a household that already has people in it is told to its
  # owners (Notifications::Kinds::MemberJoined).
  after_create_commit -> { Notifications.publish(:member_joined, subject: self, household: household, actor: user) },
    unless: -> { role == "owner" || household.pocket? }

  private def release_per_person_labels
    household.envelopes.where(owner_id: user_id).update_all(owner_id: nil)
    household.memberships.where(member_filter: user_id.to_s).update_all(member_filter: "all")
    household.bills.where(id: BillShare.where(household_id: household_id, user_id: user_id).select(:bill_id)).find_each do |bill|
      bill.shares.where(user_id: user_id).delete_all
      left = bill.shares.reload.map(&:user_id)
      if left.empty?
        bill.update_columns(split: "everyone")
      elsif bill.split == "custom"
        bill.shares.update_all(share_cents: nil)
        bill.update_columns(split: "equal")
      end
    end
  end

  # A private pocket has exactly one member: its owner. This is the last line
  # behind every path that adds people (invitations, join codes, transfers).
  private def pocket_stays_private
    return unless household&.pocket?
    errors.add(:household, "is private") if user_id != household.pocket_owner_id || role != "owner"
  end

  scope :owners, -> { where(role: "owner") }

  # The member filter on the Bills page and the table, remembered per person
  # per household: nil (everyone), this member ("mine") or another member.
  # A member who has since left reads as everyone.
  def member_filter_user_id
    case member_filter
    when "all" then nil
    when "mine" then user_id
    else household.memberships.exists?(user_id: member_filter.to_i) ? member_filter.to_i : nil
    end
  end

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
