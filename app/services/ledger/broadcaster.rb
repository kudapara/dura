module Ledger
  # After-commit Turbo Stream fan-out for one household (PRD §9). Everything
  # goes to the signed per-household stream [household, :ledger]; partials take
  # only locals so they render outside a request.
  #
  # The acting tab already gets the same table parts in its own response
  # (shared/ledger_success), usually before this broadcast arrives. So the
  # table replacements carry the submitting fetch's X-Turbo-Request-Id as
  # request-id (Turbo.current_request_id, set per request by turbo-rails'
  # RequestIdTracking), and lib/stream_dedupe.js drops streams whose id is one
  # of the tab's own recent requests: that tab renders once, from its response,
  # with or without Action Cable; every other tab renders the broadcast. Turbo
  # itself only does this for refresh streams, not for replace.
  #
  # Only parts the response also renders are tagged. The activity row
  # prepend/remove and the partner toast are not in the response, so they stay
  # untagged and still reach the acting tab.
  class Broadcaster
    include ActionView::RecordIdentifier

    def initialize(household, entry: nil, actor: nil, request_id: Turbo.current_request_id)
      @household = household
      @entry = entry
      @actor = actor
      @request_id = request_id.presence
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
      # An investment payment (or its undo) changes that section of the table.
      replace(stream, "table-investments", "tables/investments", { household: @household }) if @entry&.kind == "investment"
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
        # A spend or a cash-in is announced by its notification, which reaches
        # the other members on any page (Notifications::Live).
        partner_toast(stream) if @actor && !Notifications.covers?(@entry)
      end
    end

    private
      # Table parts the acting tab also gets from shared/ledger_success.
      def replace(stream, target, partial, locals)
        Turbo::StreamsChannel.broadcast_replace_to(*stream, target: target, partial: partial, locals: locals,
          attributes: origin)
      end

      def origin
        @request_id ? { "request-id": @request_id } : {}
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
          "loan" => "recorded a piggy loan", "write_off" => "forgave a debt",
          "exchange" => "changed money", "investment" => "paid into an investment" }.fetch(@entry.kind, "made a change")
      end
  end
end
