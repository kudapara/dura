class User < ApplicationRecord
  has_secure_password
  has_many :sessions, dependent: :destroy
  has_many :memberships, dependent: :destroy
  has_many :households, through: :memberships

  # Single use: redeeming a link stamps magic_login_used_at, which changes the
  # token's embedded value. (Keying off sessions was wrong: signing out deletes
  # the session and re-validates the link.)
  generates_token_for :magic_login, expires_in: 15.minutes do
    magic_login_used_at&.to_f
  end

  def consume_magic_login!
    update_column(:magic_login_used_at, Time.current)
  end

  normalizes :email_address, with: ->(e) { e.strip.downcase }
  normalizes :first_name, with: ->(n) { n.to_s.strip }

  validates :email_address, presence: true, uniqueness: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :first_name, presence: true, length: { maximum: 40 }
  validates :password, length: { minimum: 8 }, allow_nil: true

  def display_name
    first_name.presence || email_address.split("@").first
  end
end
