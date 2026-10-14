class Invitation < ApplicationRecord
  belongs_to :household
  belongs_to :invited_by, class_name: "User"

  normalizes :email, with: ->(e) { e.strip.downcase }

  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  has_secure_token :token, length: 32

  before_validation -> { self.expires_at ||= 7.days.from_now }, on: :create
  validate -> { errors.add(:household, "is private") if household&.pocket? }

  scope :pending, -> { where(accepted_at: nil).where("expires_at > ?", Time.current) }

  def self.find_pending!(token)
    pending.where(household: Household.shared).find_by!(token: token.to_s)
  end

  def accept!(user)
    transaction do
      lock!
      raise ActiveRecord::RecordNotFound if accepted_at || expires_at.past? || household.pocket?
      household.memberships.find_or_create_by!(user: user) { |m| m.role = "member" }
      update!(accepted_at: Time.current)
    end
  end
end
