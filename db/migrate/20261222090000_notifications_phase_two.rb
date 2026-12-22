# Notifications, phases 2 and 3 (docs/brainstorms/2026-12-21-notifications-design.md).
#
# - notification_preferences.email: for "things that need you", whether one
#   email may follow when the thing has waited a day and no phone could be
#   reached.
# - mukando_members get the same level and timed mute as household
#   memberships, so a savings group can be quietened on its own (Legal's
#   condition for group push, kanban t_683f0b2d).
# - insights.kind: the coach's mid-week heads-up is stored beside the weekly
#   check-in, one of each per household per day.
class NotificationsPhaseTwo < ActiveRecord::Migration[8.1]
  def change
    add_column :notification_preferences, :email, :boolean, null: false, default: true

    # Legal (2026-12-22): a member who agreed to the 2026-10-29 group text was
    # promised the asks, not date reminders, so existing members start at
    # "needs_me". Joining under the current text sets "all".
    add_column :mukando_members, :notifications_level, :string, null: false, default: "needs_me"
    add_column :mukando_members, :notifications_muted_until, :datetime
    add_check_constraint :mukando_members, "notifications_level IN ('all', 'needs_me', 'none')",
      name: "mukando_members_notifications_level"

    add_column :insights, :kind, :string, null: false, default: "weekly"
    add_check_constraint :insights, "kind IN ('weekly', 'heads_up')", name: "insights_kind"
    remove_index :insights, %i[household_id period_start], unique: true
    add_index :insights, %i[household_id period_start kind], unique: true
  end
end
