module Bills
  # Adding a bill: the row, who it belongs to (Bills::Responsibility; nil is
  # everyone) and its first due dates, in one transaction. Nothing moves.
  class Create
    def self.call(household:, user:, attributes:, responsibility: nil)
      bill = household.bills.new(attributes)
      bill.created_by = user
      ApplicationRecord.transaction do
        bill.save!
        Bills::Responsibility.call(bill: bill, **responsibility) if responsibility
        Bills::Occurrences.ensure_for(household, from: bill.due_on, to: household.month_range.end.to_date + 1.month)
      end
      bill
    end
  end
end
