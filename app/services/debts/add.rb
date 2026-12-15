module Debts
  # Record a debt owed outside Dura. Its first history line says what was
  # owed when it was added. Nothing moves.
  class Add
    def self.call(household:, user:, attributes:)
      debt = household.debts.new(attributes)
      debt.created_by = user
      ApplicationRecord.transaction do
        debt.save!
        debt.events.create!(household: household, actor: user, kind: "added", balance_after_cents: debt.balance_cents,
          occurred_on: household.today)
      end
      debt
    end
  end
end
