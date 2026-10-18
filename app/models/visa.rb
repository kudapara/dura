# Muchiround Visa: the shared Muchiround account (Logto, OIDC authorization
# code flow). One Visa account signs into every Muchiround app.
#
# ENV:
#   VISA_URL           Logto endpoint (default https://visa.muchiround.com;
#                      the OIDC issuer is <VISA_URL>/oidc)
#   VISA_CLIENT_ID     Dura's Visa app id
#   VISA_CLIENT_SECRET Dura's Visa app secret
#   VISA_REDIRECT_URI  optional; default <request origin>/auth/visa/callback
#
# With no client id/secret the Visa buttons stay hidden and the routes
# send people back to the password sign-in.
module Visa
  DEFAULT_URL = "https://visa.muchiround.com".freeze
  # Exactly these scopes (Legal L4): no offline_access, nothing else.
  SCOPES = %w[openid profile email].freeze
  # The link notice a person agreed to (Legal L2). Bump it when the notice copy changes.
  LINK_NOTICE_VERSION = "2026-10-18".freeze
  # Who runs what, as the link notice says it (CEO decision T-D1 2026-10-16: Kudapara Pty Ltd, reg. 2021/1861529/07).
  DURA_OPERATOR = "Kudapara Pty Ltd".freeze
  VISA_OPERATOR = "Kudapara Pty Ltd".freeze
  VISA_PRIVACY_URL = "https://muchiround.com/privacy".freeze

  # Swappable in tests: ->(session:, navigate:) { client }
  mattr_accessor :client_factory, default: lambda { |session:, navigate:|
    LogtoClient.new(config: Visa.client_config, navigate: navigate,
      storage: LogtoClient::SessionStorage.new(session))
  }

  module_function

  def url = ENV.fetch("VISA_URL", DEFAULT_URL).to_s.chomp("/").presence || DEFAULT_URL
  def client_id = ENV["VISA_CLIENT_ID"]
  def client_secret = ENV["VISA_CLIENT_SECRET"]
  def configured? = client_id.present? && client_secret.present?

  def client_config
    LogtoClient::Config.new(endpoint: url, app_id: client_id, app_secret: client_secret, scopes: SCOPES,
      include_reserved_scopes: false)
  end

  # logto 0.2.0 adds offline_access to the authorize URL whatever the config
  # says; passing this as extra_params on every sign_in pins the exact scopes.
  def sign_in_params = { "scope" => SCOPES.join(" ") }

  def client(session:, navigate:) = client_factory.call(session: session, navigate: navigate)

  def callback_url(request) = ENV["VISA_REDIRECT_URI"].presence || "#{request.base_url}/auth/visa/callback"

  # RP-initiated logout: ends the Visa session too, then comes back here.
  def sign_out_url(post_logout_redirect_uri)
    query = { client_id: client_id, post_logout_redirect_uri: post_logout_redirect_uri }.to_query
    "#{url}/oidc/session/end?#{query}"
  end
end
