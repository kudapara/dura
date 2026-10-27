require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "downcases and strips email_address" do
    user = User.new(email_address: " DOWNCASED@EXAMPLE.COM ")
    assert_equal("downcased@example.com", user.email_address)
  end

  test "table_style defaults to scattered and only takes known styles" do
    user = User.create!(first_name: "Tari", email_address: "tari@example.test", password: "password123")
    assert_equal "scattered", user.table_style
    assert_equal "scattered", user.table_layout

    user.table_style = "wonky"
    assert_not user.valid?
    assert user.errors.of_kind?(:table_style, :inclusion)

    # The CHECK constraint backs the validation up.
    assert_raises(ActiveRecord::StatementInvalid) { user.update_column(:table_style, "wonky") }
  end

  test "groups is a style of its own and offered with the others" do
    user = User.new(table_style: "groups")
    assert user.tap(&:validate).errors[:table_style].empty?
    assert_equal "groups", user.table_layout
    assert_equal %w[scattered neat list groups], User::PICKABLE_TABLE_STYLES
  end
end
