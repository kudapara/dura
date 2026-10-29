module Mukando
  # Payout order (R39): member receives the pot in month month_index.
  class Turn < ApplicationRecord
    belongs_to :cycle, class_name: "Mukando::Cycle", inverse_of: :turns
    belongs_to :member, class_name: "Mukando::Member"

    validates :month_index, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

    def due_on = cycle.due_on(month_index)
  end
end
