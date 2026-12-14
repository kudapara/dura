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

  test "appearance defaults to jacaranda, system theme and system motion" do
    user = User.new(first_name: "Rudo", email_address: "rudo-theme@example.test", password: "password123")
    assert_equal [ "jacaranda", "system", "system" ], [ user.accent, user.appearance, user.motion ]
    assert_not user.reduced_motion?
  end

  test "accent, appearance and motion only take known values" do
    user = User.new(first_name: "Rudo", email_address: "rudo-theme2@example.test", password: "password123")
    User::ACCENTS.each_key { |key| user.accent = key; assert user.tap(&:validate).errors[:accent].empty?, key }
    user.accent = "purple"
    assert_includes user.tap(&:validate).errors[:accent], "is not included in the list"
    user.accent = "msasa"
    user.appearance = "sepia"
    assert user.tap(&:validate).errors[:appearance].any?
    user.appearance = "dark"
    user.motion = "none"
    assert user.tap(&:validate).errors[:motion].any?
    user.motion = "reduced"
    assert user.valid?
    assert user.reduced_motion?
  end

  test "the database refuses an unknown accent even past validations" do
    user = create_user("Tafadzwa")
    assert_raises(ActiveRecord::StatementInvalid) { user.update_columns(accent: "neon") }
  end
end
