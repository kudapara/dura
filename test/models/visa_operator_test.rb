require "test_helper"

# The operating entity on the link notice is the CEO's T-D1 decision (2026-10-16), not a placeholder.
class VisaOperatorTest < ActiveSupport::TestCase
  test "the link notice names Kudapara Pty Ltd for Dura and for Visa" do
    assert_equal "Kudapara Pty Ltd", Visa::DURA_OPERATOR
    assert_equal "Kudapara Pty Ltd", Visa::VISA_OPERATOR
    assert_operator Visa::LINK_NOTICE_VERSION, :>=, "2026-10-18", "the notice copy changed, so its version must move"
  end
end
