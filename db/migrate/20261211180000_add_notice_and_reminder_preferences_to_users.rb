# Two per-person preferences the legal review (D2) and Harvey's section 4.3
# need:
#
#   privacy_notice_seen_version  the Privacy Notice version this person has
#                                already been shown in the app. The in-app
#                                notice (never a block) shows while it differs
#                                from Consent::PRIVACY_VERSION, so the 1.3
#                                change is announced to existing users once.
#   bill_reminder_show_amounts   whether a bill reminder notification may
#                                carry the amount. Off by default: a lock
#                                screen is visible to anyone near the phone,
#                                and the calendar feed hides amounts for the
#                                same reason.
class AddNoticeAndReminderPreferencesToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :privacy_notice_seen_version, :string
    add_column :users, :bill_reminder_show_amounts, :boolean, default: false, null: false
  end
end
