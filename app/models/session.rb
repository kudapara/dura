class Session < ApplicationRecord
  # API tokens (docs/api.md) are sessions with a token_digest. The plain token
  # is shown once, when it is issued; only its SHA-256 is stored.
  TOKEN_PREFIX = "dura_".freeze
  TOUCH_EVERY = 5.minutes

  belongs_to :user

  scope :devices, -> { where(token_digest: nil) }
  scope :api_tokens, -> { where.not(token_digest: nil) }

  normalizes :name, with: ->(n) { n.to_s.squish.first(60).presence }

  attr_reader :token

  def self.issue_token!(user:, name:, request: nil)
    token = TOKEN_PREFIX + SecureRandom.base58(40)
    session = user.sessions.create!(token_digest: digest(token), name: name.presence || "API token",
      user_agent: request&.user_agent.to_s.first(255).presence, ip_address: request&.remote_ip)
    session.instance_variable_set(:@token, token)
    session
  end

  def self.find_by_token(token)
    return nil unless token.to_s.start_with?(TOKEN_PREFIX)
    includes(:user).find_by(token_digest: digest(token))
  end

  def self.digest(token) = Digest::SHA256.hexdigest(token.to_s)

  def api_token? = token_digest.present?

  def touch_last_used!
    update_column(:last_used_at, Time.current) if last_used_at.nil? || last_used_at < TOUCH_EVERY.ago
  end
end
