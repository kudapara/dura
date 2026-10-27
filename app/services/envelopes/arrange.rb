module Envelopes
  # Saves the household's envelope arrangement (BRIEF R10/R11, groups R5-R8).
  # The one write path for order and grouping: the /arrange page, PUT
  # /api/v1/households/:hid/envelopes/order and PUT .../envelope_groups/order
  # all call it.
  #
  # Two shapes, one rule:
  #   envelope_ids: [...]
  #     The flat order, top to bottom. Groups are left as they are.
  #   groups: [{id:, envelope_ids: [...]}, ...], ungrouped_ids: [...]
  #     The full arrangement: the groups in order, each with its envelopes in
  #     order, then the ungrouped envelopes.
  # Between them the lists must name EVERY active spendable envelope exactly
  # once, and the full arrangement must name every one of the household's
  # groups exactly once. If someone added or archived an envelope, or added or
  # deleted a group, since the list was read, it raises Stale and writes
  # nothing. Otherwise, in one transaction, groups get positions 1..g and
  # envelopes 1..n (the groups' envelopes first, in group order, then the
  # ungrouped ones, so the flat order other table styles show matches), and
  # every open table gets ONE Turbo page refresh, so each member re-renders in
  # their own style. The piggy bank is never part of it (pinned, never in a
  # group). Archived envelopes keep their position and group.
  class Arrange
    class Error < StandardError; end
    # The household's envelopes (or groups) changed since the list was read.
    # Carries the current order to start again from.
    class Stale < Error
      attr_reader :current_ids, :current_group_ids

      def initialize(current_ids, current_group_ids = nil)
        @current_ids = current_ids
        @current_group_ids = current_group_ids
        super("The envelopes changed. Here's the latest.")
      end
    end
    # Malformed list: not ids, duplicates, the piggy, or ids from another household.
    class Invalid < Error; end

    def self.call(...) = new(...).call

    def initialize(household:, envelope_ids: nil, groups: nil, ungrouped_ids: nil)
      @household = household
      @raw_ids = envelope_ids
      @raw_groups = groups
      @raw_ungrouped = ungrouped_ids
    end

    # Returns the active spendable envelopes in their new order.
    def call
      layout = grouped? ? parse_groups! : nil
      ids = if grouped?
        layout.flat_map(&:last) + parse_ids!(@raw_ungrouped.nil? ? [] : @raw_ungrouped, "ungrouped_envelope_ids")
      else
        parse_ids!(@raw_ids, "envelope_ids")
      end
      raise Invalid, "envelope_ids has the same envelope twice." if ids.uniq.size != ids.size

      ordered = ApplicationRecord.transaction do
        # Lock the household's spendable rows (id order, like the ledger) so an
        # archive can't slip in between the set check and the write. Groups get
        # NO KEY UPDATE so a concurrent group delete waits, while an envelope
        # save's FK check (KEY SHARE) on a group doesn't.
        current = @household.envelopes.spendable.order(:id).lock.to_a
        groups = grouped? ? @household.envelope_groups.order(:id).lock("FOR NO KEY UPDATE").to_a : []
        check_known!(ids)
        check_groups_known!(layout.map(&:first)) if grouped?
        stale! unless current.map(&:id).sort == ids.sort
        stale! if grouped? && groups.map(&:id).sort != layout.map(&:first).sort

        write_group_positions(groups, layout) if grouped?
        group_of = grouped? ? layout.each_with_object({}) { |(gid, eids), h| eids.each { |e| h[e] = gid } } : {}
        by_id = current.index_by(&:id)
        ids.each_with_index.map do |id, i|
          envelope = by_id.fetch(id)
          changes = {}
          changes[:position] = i + 1 unless envelope.position == i + 1
          changes[:envelope_group_id] = group_of[id] if grouped? && envelope.envelope_group_id != group_of[id]
          envelope.update_columns(**changes, updated_at: Time.current) if changes.any?
          envelope
        end
      end
      @household.broadcast_table_refresh
      ordered
    end

    private
      def grouped? = !@raw_groups.nil?

      def parse_ids!(raw, name)
        unless raw.is_a?(Array) && raw.all? { |v| v.to_s.match?(/\A\d+\z/) }
          raise Invalid, "#{name} must be a list of envelope ids."
        end
        raw.map { |v| v.to_s.to_i }
      end

      # [[group_id, [envelope_id, ...]], ...] in the given order. Takes a list
      # of {id:, envelope_ids:} (JSON) or an index-keyed hash (form params,
      # groups[0][id]=...). A group with no envelopes may omit envelope_ids.
      def parse_groups!
        raw = plain(@raw_groups)
        raw = raw.sort_by { |k, _| k.to_s.to_i }.map(&:last) if raw.is_a?(Hash) && raw.keys.all? { |k| k.to_s.match?(/\A\d+\z/) }
        shape = "groups must be a list of {\"id\": ..., \"envelope_ids\": [...]}."
        raise Invalid, shape unless raw.is_a?(Array)
        layout = raw.map do |g|
          g = plain(g)
          raise Invalid, shape unless g.is_a?(Hash)
          g = g.stringify_keys
          raise Invalid, "Each group needs its id." unless g["id"].to_s.match?(/\A\d+\z/)
          [ g["id"].to_s.to_i, parse_ids!(g["envelope_ids"].nil? ? [] : g["envelope_ids"], "envelope_ids") ]
        end
        raise Invalid, "groups has the same group twice." if layout.map(&:first).uniq.size != layout.size
        layout
      end

      def plain(value) = value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : value

      # Every id must be one of THIS household's envelopes (tenancy), and not
      # the piggy. Archived ones are known: that's a stale list, not a bad one.
      def check_known!(ids)
        known = @household.envelopes.where(id: ids).pluck(:id, :kind).to_h
        unknown = ids - known.keys
        raise Invalid, "No such envelope: #{unknown.join(", ")}." if unknown.any?
        raise Invalid, "The piggy bank stays where it is; leave it out of the order." if known.value?("piggy")
      end

      # Every group id must be one of THIS household's groups. A deleted group
      # looks the same as another household's, so both land here; a group
      # added meanwhile is caught by the set check (stale).
      def check_groups_known!(group_ids)
        unknown = group_ids - @household.envelope_groups.where(id: group_ids).pluck(:id)
        raise Invalid, "No such group: #{unknown.join(", ")}." if unknown.any?
      end

      def stale!
        raise Stale.new(@household.envelopes.spendable.ordered.ids, grouped? ? @household.envelope_groups.ordered.ids : nil)
      end

      def write_group_positions(groups, layout)
        by_id = groups.index_by(&:id)
        layout.each_with_index do |(gid, _), i|
          group = by_id.fetch(gid)
          group.update_columns(position: i + 1, updated_at: Time.current) unless group.position == i + 1
        end
      end
  end
end
