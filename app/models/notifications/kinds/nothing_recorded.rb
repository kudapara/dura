module Notifications
  module Kinds
    # Nothing has been recorded in a household for a while. Told once after
    # 7 days and once more after 21, then not again until something is
    # recorded (the key carries the last entry).
    class NothingRecorded < Kind
      self.key = "nothing_recorded"
      self.category = "coach"
      self.wait = 20.seconds
      self.ttl = 1.day
      self.toast = false

      def self.dedup_key(subject, params = {}) = "#{key}:#{subject.id}:#{params["last_entry_id"]}:#{params["days"]}"

      def icon = "notebook"
      def visible? = subject.present?
      # Something was recorded since: no longer true.
      def still_true? = visible? && !household.entries.where("id > ?", params["last_entry_id"].to_i).exists?
      def text = "Nothing recorded in #{household.name} for #{days} days"
      def push_title = "Nothing recorded for #{days} days"
      def push_body(amounts:) = "A minute now keeps #{household.name}'s envelopes true."

      private
        def days = params["days"].to_i
    end
  end
end
