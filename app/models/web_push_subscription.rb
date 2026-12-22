# One installed PWA (browser + device) that agreed to receive push
# notifications for one person. The endpoint is a capability URL: anyone with
# it can push to that device, so it is never logged and only its digest is
# indexed. A subscription is deleted when the push service says it is gone
# (404/410), and on sign-out of that device if the person asks.
#
# The endpoint and its keys are encrypted at rest. Dura's server POSTs to the
# endpoint, so only real browser push services are accepted: without that,
# anyone signed in could point the server at a URL of their choosing.
class WebPushSubscription < ApplicationRecord
  # jmt17.google.com is Google's push host for Chromium builds that are not
  # Google Chrome. Subdomains count (web.push.apple.com, *.notify.windows.com).
  PUSH_SERVICE_HOSTS = %w[fcm.googleapis.com android.googleapis.com jmt17.google.com
    updates.push.services.mozilla.com push.apple.com notify.windows.com].freeze

  belongs_to :user

  encrypts :endpoint, :p256dh, :auth

  validates :endpoint, presence: true
  validates :p256dh, :auth, presence: true
  validate :endpoint_is_a_push_service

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

  def self.push_service_url?(url)
    uri = URI.parse(url.to_s)
    host = uri.host.to_s.downcase
    uri.is_a?(URI::HTTPS) && uri.userinfo.nil? && [ nil, 443 ].include?(uri.port) &&
      PUSH_SERVICE_HOSTS.any? { |allowed| host == allowed || host.end_with?(".#{allowed}") }
  rescue URI::InvalidURIError
    false
  end

  # Sends one payload to this device and keeps its health. True when the push
  # service took it. A device the service no longer knows is deleted.
  def push(payload, **options)
    WebPush.deliver(self, payload, **options)
    update_columns(last_delivered_at: Time.current, failure_count: 0)
    true
  rescue WebPush::Gone
    destroy
    false
  rescue WebPush::Error
    update_columns(failure_count: failure_count + 1)
    false
  end

  private
    def endpoint_is_a_push_service
      return if endpoint.blank? || self.class.push_service_url?(endpoint)
      errors.add(:endpoint, "is not a browser push service")
    end

    def digest_endpoint
      self.endpoint_digest = Digest::SHA256.hexdigest(endpoint.to_s) if endpoint.present?
    end
end
