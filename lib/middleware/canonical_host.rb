# Sends every request for another host name to the canonical one, keeping the
# path and query. Off unless CANONICAL_HOST is set, so development, tests and
# preview deployments are untouched.
#
# 308 rather than 301: it keeps the method and body, so a form posted from a
# page that was open on the old host still lands.
#
# A few paths are answered on whatever host they arrive at, because the thing
# calling them does not follow redirects or is tied to the old origin:
#   /up              the proxy's health check (arrives as localhost)
#   /api/            the CLI and API clients, which hold a saved base URL
#   /calendar/feed.ics  calendar apps subscribed to the old address
#   /service-worker, /manifest, /push_subscriptions
#                    installed apps and push subscriptions belong to the
#                    origin they were created on; a redirected worker script
#                    is refused by browsers
module Middleware
  class CanonicalHost
    EXEMPT = %r{\A/(?:up|api(?:/.*)?|calendar/feed\.ics|service-worker(?:\.js)?|manifest(?:\.json)?|push_subscriptions)\z}

    def initialize(app, host: ENV["CANONICAL_HOST"])
      @app = app
      @host = host.to_s.strip.downcase.presence
    end

    def call(env)
      return @app.call(env) unless @host

      request = Rack::Request.new(env)
      return @app.call(env) if request.host.to_s.downcase == @host || EXEMPT.match?(request.path)

      location = "https://#{@host}#{request.fullpath}"
      [ 308, { "location" => location, "content-type" => "text/plain; charset=utf-8", "cache-control" => "no-store" }, [ "Moved to #{location}\n" ] ]
    end
  end
end
