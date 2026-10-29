module Mukando
  # An invitation to join (R19, R50, D-3). It holds the email address and
  # nothing else about the person; accepting deletes it, and an unaccepted one
  # is deleted VALID_FOR after it was sent (Mukando::PurgeInvitesJob).
  # Only the keeper sees pending invite emails (M11).
  class Invite < ApplicationRecord
    VALID_FOR = 30.days

    belongs_to :group, class_name: "Mukando::Group", inverse_of: :invites
    belongs_to :invited_by_member, class_name: "Mukando::Member"

    has_secure_token :token, length: 32
    normalizes :email, with: ->(e) { e.to_s.strip.downcase }

    validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }

    before_validation -> { self.expires_at ||= VALID_FOR.from_now }, on: :create

    scope :live, -> { where("expires_at > ?", Time.current) }
    scope :lapsed, ->(now = Time.current) { where(expires_at: ..now) }

    def self.find_live!(token) = live.find_by!(token: token.to_s)

    # Returns how many were deleted (a count only: it is logged).
    def self.purge_lapsed!(now: Time.current) = lapsed(now).delete_all
  end
end
