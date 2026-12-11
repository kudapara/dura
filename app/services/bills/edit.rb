module Bills
  # Saving a bill's plan ("all future"): the bill row changes, and the
  # occurrences that haven't happened yet follow it.
  #
  #   * amount changed: future unpaid occurrences take the new amount;
  #   * due_on or repeat changed: future occurrences with no payments are
  #     removed and regenerated from the new anchor (any that are paid stay as
  #     history, so a spend is never orphaned).
  #
  # "This one" is Bills::EditOccurrence.
  class Edit
    def self.call(bill:, attributes:)
      bill.assign_attributes(attributes)
      anchor_changed = bill.due_on_changed? || bill.repeat_changed?
      amount_changed = bill.amount_cents_changed?
      ApplicationRecord.transaction do
        bill.save!
        if anchor_changed
          bill.occurrences.where(due_on: bill.household.today..).where.missing(:payments).delete_all
          Bills::Occurrences.ensure_for(bill.household, from: [ bill.due_on, bill.household.today ].max,
            to: bill.household.month_range.end.to_date + 1.month)
        elsif amount_changed
          bill.occurrences.where(due_on: bill.household.today..).each do |occurrence|
            next if occurrence.paid_cents.positive?
            occurrence.update!(amount_cents: bill.amount_cents)
          end
        end
      end
      bill
    end
  end
end
