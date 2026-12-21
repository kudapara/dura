require "test_helper"

class CanonicalHostTest < ActiveSupport::TestCase
  APP = ->(_env) { [ 200, {}, [ "ok" ] ] }

  def call(url, host: "durafinance.co.zw", method: "GET")
    Middleware::CanonicalHost.new(APP, host: host).call(Rack::MockRequest.env_for(url, method: method))
  end

  test "does nothing when no canonical host is set" do
    assert_equal 200, call("https://dura.muchiround.com/budget", host: nil).first
    assert_equal 200, call("https://dura.muchiround.com/budget", host: " ").first
  end

  test "serves the canonical host" do
    assert_equal 200, call("https://durafinance.co.zw/budget").first
  end

  test "redirects other hosts, keeping path, query and method" do
    status, headers, = call("https://dura.muchiround.com/guides/start?ref=a%20b", method: "POST")
    assert_equal 308, status
    assert_equal "https://durafinance.co.zw/guides/start?ref=a%20b", headers["location"]

    status, headers, = call("http://www.durafinance.co.zw/")
    assert_equal 308, status
    assert_equal "https://durafinance.co.zw/", headers["location"]
  end

  test "answers machine paths on the host they arrive at" do
    %w[/up /api /api/v1/envelopes /calendar/feed.ics?token=abc /service-worker /service-worker.js /manifest /manifest.json /push_subscriptions].each do |path|
      assert_equal 200, call("https://dura.muchiround.com#{path}").first, path
    end
  end

  test "does not exempt look-alike paths" do
    %w[/upgrade /apix /calendar/feed.icsx /settings/calendar].each do |path|
      assert_equal 308, call("https://dura.muchiround.com#{path}").first, path
    end
  end
end
