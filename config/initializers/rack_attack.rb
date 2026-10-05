# Auth throttles on top of the per-action rate_limit calls (PRD §10).
class Rack::Attack
  Rack::Attack.cache.store = Rails.cache

  AUTH_PATHS = %w[/session /registration /passwords /magic_link /join].freeze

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

  self.throttled_responder = ->(_req) { [ 429, { "content-type" => "text/plain" }, [ "Too many attempts. Wait a few minutes and try again.\n" ] ] }
end

Rails.application.config.middleware.use Rack::Attack unless Rails.env.test?
