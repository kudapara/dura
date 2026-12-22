module Notifications
  module Kinds
    # Another member recorded a spend. Spends by one person in one household
    # within a quarter of an hour are one line ("Tari recorded 3 spends"), so a
    # shopping trip or a scanned receipt is one notification, not ten.
    class SpendRecorded < Kind
      self.key = "spend_recorded"
      self.category = "money"
      self.bundle_window = 15.minutes
      self.capped = true
      self.ttl = 6.hours

      class << self
        def bundle_key(subject:, household:, actor:) = "spends:#{household.id}:#{actor&.id}"
        def dedup_key(subject, _params = {}) = "spend:entry:#{subject.id}"
        def params_for(subject) = { "entry_ids" => [ subject.id ] }

        def join(notification, subject, _params = {})
          ids = Array(notification.params["entry_ids"]) | [ subject.id ]
          notification.params = notification.params.merge("entry_ids" => ids)
          notification.count = ids.size
        end
      end

      def icon = "receipt"
      def visible? = entries.any?

      def text
        return "#{who} recorded #{entries.size} spends" if entries.many?
        "#{who} recorded a spend from #{envelope_name(entries.first)}"
      end

      def detail
        return money(entries.first.spend.amount_cents, currency_of(entries.first)) if entries.one?
        totals.map { |code, cents| money(cents, code) }.to_sentence
      end

      def path = entries.one? ? routes.entry_path(entries.first) : routes.entries_path

      def push_title = entries.many? ? "#{who} recorded #{entries.size} spends" : "#{who} recorded a spend"

      def push_body(amounts:)
        if entries.many?
          amounts ? "#{detail} in #{household.name}" : "In #{household.name}"
        else
          amounts ? "#{detail} from #{envelope_name(entries.first)}" : "From #{envelope_name(entries.first)}"
        end
      end

      # "Only spends above an amount": a spend from an envelope the person
      # keeps always counts, whatever its size.
      def push_for?(preference)
        over = preference.options["spends_over_cents"].to_i
        return true unless over.positive?
        entries.any? { |entry| entry.spend.amount_cents >= over || entry.spend.budget_envelope.owner_id == user.id }
      end

      private
        # The spends that still stand: an undone one drops out of the line.
        def entries
          @entries ||= household.entries.live.where(kind: "spend", id: Array(params["entry_ids"]))
            .includes(spend: :budget_envelope).order(:id).select(&:spend)
        end

        def envelope_name(entry) = entry.spend.budget_envelope.label
        def currency_of(entry) = entry.spend.budget_envelope.currency_code
        def totals = entries.group_by { |e| currency_of(e) }.transform_values { |rows| rows.sum { |e| e.spend.amount_cents } }
    end
  end
end
