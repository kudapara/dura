module Debts
  # Remember the planner's strategy and extra for the household. A
  # preference, not money: any member can change it, for everyone.
  class SavePreferences
    def self.call(household:, strategy: nil, extra_cents: nil)
      prefs = DebtPlan.for(household)
      prefs.strategy = strategy if strategy.present?
      unless extra_cents.nil?
        unless extra_cents.is_a?(Integer) && extra_cents >= 0
          raise Ledger::Error, "The extra each month must be an amount, zero or more."
        end
        prefs.extra_cents = [ extra_cents, DebtPlan::MAX_EXTRA_CENTS ].min
      end
      raise Ledger::Error, "Pick highest interest first or smallest balance first." unless prefs.valid?
      prefs.save! if prefs.changed? || prefs.new_record?
      prefs
    rescue ActiveRecord::RecordNotUnique
      household.reload_debt_plan
      retry
    end
  end
end
