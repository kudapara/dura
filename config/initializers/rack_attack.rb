# Auth throttles on top of the per-action rate_limit calls (PRD §10).
class Rack::Attack
  Rack::Attack.cache.store = Rails.cache

  AUTH_PATHS = %w[/session /registration /passwords /magic_link /join /api/v1/tokens /auth/visa /auth/visa/link].freeze

  throttle("auth/ip", limit: 30, period: 5.minutes) do |req|
    req.ip if req.post? && AUTH_PATHS.include?(req.path)
  end

  throttle("auth/email", limit: 10, period: 15.minutes) do |req|
    if req.post? && %w[/session /magic_link /passwords].include?(req.path)
      req.params["email_address"].to_s.downcase.strip.presence
    end
  end

  throttle("invitations/ip", limit: 20, period: 10.minutes) do |req|
    req.ip if req.path.start_with?("/invitations/")
  end

  # The public calendar feed and the snooze link take their credential in the
  # query string: throttle by IP so a leaked or guessed link cannot be
  # hammered (a feed read also materialises the window's bill occurrences).
  throttle("calendar/ip", limit: 120, period: 5.minutes) do |req|
    req.ip if req.get? && (req.path.start_with?("/calendar/") || req.path == "/bill_reminders/snooze")
  end

  # API clients (docs/api.md): per token, generous enough for an agent working
  # through a month of receipts, tight enough to stop a runaway loop.
  throttle("api/token", limit: 600, period: 5.minutes) do |req|
    auth = req.get_header("HTTP_AUTHORIZATION").to_s
    Digest::SHA256.hexdigest(auth) if req.path.start_with?("/api/") && auth.present?
  end

  throttle("api/ip", limit: 1200, period: 5.minutes) do |req|
    req.ip if req.path.start_with?("/api/")
  end

  self.throttled_responder = lambda do |req|
    if req.path.start_with?("/api/")
      body = { error: { code: "rate_limited", message: "Too many requests. Wait a few minutes and try again." } }.to_json
      [ 429, { "content-type" => "application/json", "retry-after" => "60" }, [ body ] ]
    else
      [ 429, { "content-type" => "text/plain" }, [ "Too many attempts. Wait a few minutes and try again.\n" ] ]
    end
  end
end

Rails.application.config.middleware.use Rack::Attack unless Rails.env.test?
