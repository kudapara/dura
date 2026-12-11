# One installed PWA (browser + device) that agreed to receive push
# notifications for one person. The endpoint is a capability URL: anyone with
# it can push to that device, so it is never logged and only its digest is
# indexed. A subscription is deleted when the push service says it is gone
# (404/410), and on sign-out of that device if the person asks.
class WebPushSubscription < ApplicationRecord
  belongs_to :user

  validates :endpoint, presence: true
  validates :p256dh, :auth, presence: true

  before_validation :digest_endpoint

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  # What the browser's PushSubscription.toJSON() gives us, e.g.
  # { "endpoint" => ..., "keys" => { "p256dh" => ..., "auth" => ... } }.
  def self.from_browser(user, payload, user_agent: nil)
    keys = payload["keys"] || payload[:keys] || {}
    new(user: user, endpoint: payload["endpoint"] || payload[:endpoint],
      p256dh: keys["p256dh"] || keys[:p256dh], auth: keys["auth"] || keys[:auth],
      user_agent: user_agent.to_s.truncate(200))
  end

  private
    def digest_endpoint
      self.endpoint_digest = Digest::SHA256.hexdigest(endpoint.to_s) if endpoint.present?
    end
end
