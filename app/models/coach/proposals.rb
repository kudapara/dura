module Coach
  # The registry of changes the coach may draft (PRD §8.7). A proposal type is
  # one small class under Coach::Proposals that says:
  #
  #   * which tool the model calls to draft it (tool_description, tool_param),
  #   * how the model's words become typed attributes, resolved through the
  #     household (from_tool),
  #   * how to validate them against the household's own records (validate),
  #   * what the card says will change (summary, detail),
  #   * how to do it, through the app's normal service, as the confirming user
  #     (apply!), returning what to show afterwards.
  #
  # To add a type: write the class, then add it to TYPES. Its tool, card line,
  # confirm path and tests' shared checks follow from the class.
  module Proposals
    MAX_LINES = 5
    TTL = 24.hours

    # A service said no (or a record changed since the draft): the message is
    # shown on the card, and nothing in the card is applied.
    class Failed < StandardError; end

    def self.types
      [ Spend, Move, NewBill, SetGoal, SetBudget, ReminderTiming, NotificationSetting, AddGroceryItems, ItemiseSpend ]
    end

    def self.find(key) = types.find { it.key == key.to_s }

    # A stored line back into its typed object. An unknown type (removed
    # since, or a tampered row) loads as Unknown, which never validates.
    def self.load(payload, household:, user:)
      payload = payload.to_h.stringify_keys
      type = find(payload["type"])
      type ? type.from_payload(payload, household: household, user: user) : Unknown.new(household: household, user: user, type: payload["type"])
    end
  end
end
