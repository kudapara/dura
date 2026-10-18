# Stands in for LogtoClient in tests: no network, no JWTs. Claims come back as
# the gem's own LogtoCore::IdTokenClaims struct, so key handling matches prod.
class FakeVisaClient
  cattr_accessor :claims, default: {}
  cattr_accessor :fail_callback, default: false
  # What the last sign_in passed as extra_params (Legal L4 scope pinning).
  cattr_accessor :last_extra_params

  def initialize(navigate:)
    @navigate = navigate
  end

  def sign_in(redirect_uri:, extra_params: nil)
    self.class.last_extra_params = extra_params
    @navigate.call("https://visa.test/oidc/auth?#{{ redirect_uri: redirect_uri }.merge(extra_params.to_h).to_query}")
  end

  def handle_sign_in_callback(url:)
    raise LogtoError::SessionMismatchError, "state mismatch" if fail_callback
  end

  def id_token_claims = LogtoCore::IdTokenClaims.new(**claims)
end

module VisaTestHelper
  VISA_ENV = { "VISA_CLIENT_ID" => "dura-test-client", "VISA_CLIENT_SECRET" => "test-secret", "VISA_URL" => "https://visa.test" }.freeze

  def with_visa(configured: true)
    saved = VISA_ENV.keys.index_with { |k| ENV[k] }
    saved_factory = Visa.client_factory
    VISA_ENV.each { |k, v| ENV[k] = configured ? v : nil }
    Visa.client_factory = ->(session:, navigate:) { FakeVisaClient.new(navigate: navigate) }
    Rails.cache.clear # rate_limit counters live in the memory store
    yield
  ensure
    saved.each { |k, v| ENV[k] = v }
    Visa.client_factory = saved_factory
    FakeVisaClient.claims = {}
    FakeVisaClient.fail_callback = false
    FakeVisaClient.last_extra_params = nil
  end

  # "Link my account" / "Not now" on whichever link notice the callback showed.
  def accept_visa_notice
    path = response.location.to_s.include?(visa_welcome_path) ? visa_welcome_path : visa_confirm_path
    post path
  end

  def decline_visa_notice
    path = response.location.to_s.include?(visa_welcome_path) ? visa_welcome_path : visa_confirm_path
    delete path
  end

  # Full round trip: Dura -> Visa -> Dura callback, as `claims`.
  def visa_round_trip(claims = nil, start: visa_sign_in_path, params: {}, **claim_kw)
    FakeVisaClient.claims = claims || claim_kw
    post start, params: params
    assert_response :redirect
    assert_match %r{\Ahttps://visa\.test/oidc/auth}, response.location
    get visa_callback_path(code: "code", state: "state")
  end

  def signed_in_user
    id = cookies[:session_id].presence && ActionDispatch::TestRequest.create.cookie_jar.tap { |j| j[:session_id] = cookies[:session_id] }.signed[:session_id]
    Session.find_by(id: id)&.user
  end
end
