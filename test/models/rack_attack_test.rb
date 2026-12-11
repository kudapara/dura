require "test_helper"

# The calendar feed and the snooze link carry their credential in the query
# string, so Rack::Attack is what bounds a hammered link. The middleware is
# off in test (config/initializers/rack_attack.rb), so this reads the throttle
# itself against the real memory cache store.
class RackAttackTest < ActiveSupport::TestCase
  def request(path)
    Rack::Attack::Request.new(Rack::MockRequest.env_for(path, "REMOTE_ADDR" => "203.0.113.9"))
  end

  test "the calendar throttle covers the public feed and the snooze link, not other paths" do
    throttle = Rack::Attack.throttles.fetch("calendar/ip")

    assert_equal "203.0.113.9", throttle.block.call(request("/calendar/feed.ics?token=x"))
    assert_equal "203.0.113.9", throttle.block.call(request("/bill_reminders/snooze?token=x"))
    assert_nil throttle.block.call(request("/bills"))
    assert_nil throttle.block.call(request("/api/v1/households"))
  end

  test "the calendar throttle stops a link hammered past its limit" do
    Rails.cache.clear
    throttle = Rack::Attack.throttles.fetch("calendar/ip")
    feed = request("/calendar/feed.ics?token=x")

    (throttle.limit + 1).times { throttle.matched_by?(feed) }
    assert throttle.matched_by?(feed)

    # A different address has its own budget.
    other = Rack::Attack::Request.new(Rack::MockRequest.env_for("/calendar/feed.ics?token=x", "REMOTE_ADDR" => "203.0.113.10"))
    assert_not throttle.matched_by?(other)
  end
end
