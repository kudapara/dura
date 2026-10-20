require "test_helper"

class WeeklyDigestTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @user = owner_of(@household)
  end

  test "one row per household, member and week (unique index)" do
    WeeklyDigest.create!(household: @household, user: @user, period_start: Date.new(2026, 10, 19), sent_at: Time.current)
    assert_raises(ActiveRecord::RecordNotUnique) do
      WeeklyDigest.create!(household: @household, user: @user, period_start: Date.new(2026, 10, 19), sent_at: Time.current)
    end
    assert WeeklyDigest.create!(household: @household, user: @user, period_start: Date.new(2026, 10, 26), sent_at: Time.current)
  end

  test "rows go when the household or the user is deleted" do
    other = create_user("Rudo")
    @household.memberships.create!(user: other, role: "member")
    WeeklyDigest.create!(household: @household, user: @user, period_start: Date.new(2026, 10, 19), sent_at: Time.current)
    WeeklyDigest.create!(household: @household, user: other, period_start: Date.new(2026, 10, 19), sent_at: Time.current)

    ActiveRecord::Base.connection.execute("DELETE FROM users WHERE id = #{other.id}")
    assert_equal [ @user.id ], WeeklyDigest.pluck(:user_id)
    ActiveRecord::Base.connection.execute("DELETE FROM households WHERE id = #{@household.id}")
    assert_empty WeeklyDigest.all
  end

  test "users are subscribed by default" do
    assert create_user("New").digest_subscribed?
    assert_includes User.digest_subscribed, @user
  end
end
