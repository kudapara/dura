# Preview at /rails/mailers. Built from the dev database with unsaved bills; nothing is saved.
class BillRemindersMailerPreview < ActionMailer::Preview
  def reminder
    household, user = sample
    BillRemindersMailer.reminder(user, household, occurrences(household))
  end

  def test_message
    household, user = sample
    BillRemindersMailer.test_message(user, household, occurrences(household).first(1))
  end

  private
    def sample
      household = Household.shared.first || Household.first
      [ household, household.users.order(:id).first ]
    end

    def occurrences(household)
      envelope = household.envelopes.first
      today = household.today
      [ [ "ZESA prepaid", 40_00, 2 ], [ "School fees", 50_00, 3 ] ].map do |name, cents, days|
        bill = Bill.new(household: household, name: name, amount_cents: cents, envelope: envelope)
        BillOccurrence.new(bill: bill, amount_cents: cents, due_on: today + days)
      end
    end
end
