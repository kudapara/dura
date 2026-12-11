# The delivery log for one nudge: a due date, a person, a channel and which
# nudge it was. The unique index is the idempotency guarantee, so a retried job
# or a second worker can never send the same nudge twice.
#
#   early     days_before days ahead (the person's "how early" setting)
#   one_day   the day before
#   day       on the due date, still unpaid
#
# Push notifications carry a snooze link ("Snooze to tomorrow"): snoozing sets
# snoozed_on and clears sent_at, and the next run sends it again once that date
# arrives. The signed token expires after 3 days, so an old notification's link
# stops working.
class BillReminder < ApplicationRecord
  CHANNELS = %w[email push].freeze
  KINDS = %w[early one_day day].freeze

  belongs_to :household
  belongs_to :user
  belongs_to :bill_occurrence

  generates_token_for :snooze, expires_in: 3.days do
    [ sent_at&.to_f, snoozed_on&.to_s ]
  end

  def self.snooze_for(token)
    find_by_token_for(:snooze, token.to_s)
  end

  # Nudges this row again tomorrow (household time), unless it is already
  # waiting for a later date.
  def snooze!(on: nil)
    on ||= household.today + 1
    return false if snoozed_on.present? && snoozed_on > on
    update!(snoozed_on: on, sent_at: nil)
    true
  end

  def pending?(today = household.today)
    sent_at.nil? && snoozed_on.present? && snoozed_on <= today
  end
end
