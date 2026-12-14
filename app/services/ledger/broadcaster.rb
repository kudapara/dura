module Ledger
  # After-commit Turbo Stream fan-out for one household (PRD §9). Everything
  # goes to the signed per-household stream [household, :ledger]; partials take
  # only locals so they render outside a request.
  class Broadcaster
    include ActionView::RecordIdentifier

    def initialize(household, entry: nil, actor: nil)
      @household = household
      @entry = entry
      @actor = actor
    end

    def broadcast
      snapshot = Ledger::Snapshot.new(@household)
      locals = { household: @household, snapshot: snapshot }
      stream = [ @household, :ledger ]

      replace(stream, "table_header", "tables/header", locals)
      replace(stream, "ious", "tables/ious", locals)
      replace(stream, "piggy_card", "tables/piggy", locals)
      affected_envelopes(snapshot).each do |envelope|
        replace(stream, dom_id(envelope, :card), "tables/envelope_card", locals.merge(envelope: envelope))
      end
      group_totals(stream, snapshot)
      replace(stream, "stamps", "tables/stamps", locals)
      replace(stream, "recent_entries", "tables/recent", locals)

      if @entry
        row_entry = @entry.reversal? ? nil : @entry
        if @entry.reversal?
          Turbo::StreamsChannel.broadcast_remove_to(*stream, target: dom_id(@entry.reversed_entry))
        elsif row_entry
          Turbo::StreamsChannel.broadcast_prepend_to(*stream, target: "activity_entries",
            partial: "entries/entry", locals: { entry: row_entry, household: @household })
        end
        partner_toast(stream) if @actor
      end
    end

    private
      def replace(stream, target, partial, locals)
        Turbo::StreamsChannel.broadcast_replace_to(*stream, target: target, partial: partial, locals: locals)
      end

      def affected_envelopes(snapshot)
        ids = if @entry
          ids = @entry.postings.select { |p| p.account_type == "Envelope" }.map { |p| p.account_id.to_i }
          ids << @entry.spend.budget_envelope_id if @entry.spend
          ids << @entry.reversed_entry.spend.budget_envelope_id if @entry.reversed_entry&.spend
          ids.uniq
        else
          snapshot.spendable.map(&:id)
        end
        snapshot.spendable.select { |e| ids.include?(e.id) }
      end

      # Groups-style section headers show the cash inside, so they follow the
      # cards. Same HTML for everyone; tables in other styles have no such
      # targets and ignore it.
      def group_totals(stream, snapshot)
        return if snapshot.groups.empty?
        locals = { household: @household }
        snapshot.groups.each do |group|
          replace(stream, dom_id(group, :totals), "tables/group_totals",
            locals.merge(id: dom_id(group, :totals), envelopes: snapshot.in_group(group)))
        end
        replace(stream, "envelope_group_other_totals", "tables/group_totals",
          locals.merge(id: "envelope_group_other_totals", envelopes: snapshot.ungrouped))
      end

      def partner_toast(stream)
        Turbo::StreamsChannel.broadcast_action_to(*stream, action: "partner_toast",
          attributes: { "data-actor-id": @actor.id, "data-message": "#{@actor.display_name} #{verb}" })
      end

      def verb
        return "undid an entry" if @entry.reversal?
        { "cash_in" => "cashed in and stuffed the envelopes", "spend" => "added a spend",
          "move" => "moved cash", "settle" => "squared up an IOU", "adjustment" => "counted the cash",
          "loan" => "recorded a piggy loan", "write_off" => "forgave a debt" }.fetch(@entry.kind, "made a change")
      end
  end
end
