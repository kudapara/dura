require "test_helper"

# The operating entity on the link notice is the CEO's T-D1 decision (2026-10-16), not a placeholder.
class VisaOperatorTest < ActiveSupport::TestCase
  test "the link notice names Kudapara Pty Ltd for Dura and for Visa" do
    assert_equal "Kudapara Pty Ltd", Visa::DURA_OPERATOR
    assert_equal "Kudapara Pty Ltd", Visa::VISA_OPERATOR
    assert_operator Visa::LINK_NOTICE_VERSION, :>=, "2027-01-01", "the notice copy changed, so its version must move"
  end

  test "the default address is Muchiround ID" do
    with_env("VISA_URL" => nil) { assert_equal "https://id.muchiround.com", Visa.url }
    assert_equal "https://id.muchiround.com", Visa::ABOUT_URL
  end

  # LogtoClient caches the discovery document and keys in Rails.cache. With no
  # address in the key, a moved server kept being read from the old cache.
  test "the Logto cache scope changes with the address" do
    scope = ->(url) { with_env("VISA_URL" => url, "VISA_CLIENT_ID" => "dura-test-client") { Visa.cache_scope } }

    assert_equal "dura-test-client@id.muchiround.com", scope.("https://id.muchiround.com")
    assert_equal scope.("https://id.muchiround.com"), scope.("https://id.muchiround.com/"), "a trailing slash is the same server"
    assert_not_equal scope.("https://visa.muchiround.com"), scope.("https://id.muchiround.com")
    assert_equal "dura-test-client@localhost:3001", scope.("http://localhost:3001")
  end

  test "the cache handed to the Logto client is kept apart for each address" do
    cache_for = ->(url) { with_env("VISA_URL" => url, "VISA_CLIENT_ID" => "dura-test-client") { Visa.cache } }
    saved, Rails.cache = Rails.cache, ActiveSupport::Cache::MemoryStore.new
    cache_for.("https://visa.muchiround.com").set("oidc_config", { "issuer" => "https://visa.muchiround.com/oidc" })

    assert_nil cache_for.("https://id.muchiround.com").get("oidc_config"), "the old address's discovery document must not be reused"
    assert_equal "https://visa.muchiround.com/oidc", cache_for.("https://visa.muchiround.com").get("oidc_config")["issuer"]
    assert Rails.cache.exist?("logto_cache_dura-test-client@visa.muchiround.com_oidc_config")
  ensure
    Rails.cache = saved if saved
  end

  private
    def with_env(vars)
      saved = vars.keys.index_with { ENV[it] }
      vars.each { |k, v| ENV[k] = v }
      yield
    ensure
      saved.each { |k, v| ENV[k] = v }
    end
end
