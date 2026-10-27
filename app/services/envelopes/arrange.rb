module Envelopes
  # Saves the household's envelope order (BRIEF R10/R11). The one write path for
  # order: the /arrange page, the Settings up/down arrows and
  # PUT /api/v1/households/:hid/envelopes/order all call it.
  #
  # Takes the FULL list of active spendable envelope ids, top to bottom. The
  # order is household-wide (everyone sees the same order). If the submitted set
  # isn't exactly the household's current active spendable set (someone added
  # or archived an envelope meanwhile), it raises Stale and writes nothing.
  # Otherwise positions become 1..n in one transaction and every open table
  # gets a Turbo page refresh, so each member re-renders in their own style.
  # The piggy bank is never part of the order (pinned, position untouched).
  class Arrange
    class Error < StandardError; end
    # The household's envelopes changed since the list was read. Re-read, retry.
    class Stale < Error
      attr_reader :current_ids

      def initialize(current_ids)
        @current_ids = current_ids
        super("The envelopes changed. Here's the latest.")
      end
    end
    # Malformed list: not ids, duplicates, the piggy, or ids from another household.
    class Invalid < Error; end

    def self.call(...) = new(...).call

    def initialize(household:, envelope_ids:)
      @household = household
      @raw_ids = envelope_ids
    end

    # Returns the active spendable envelopes in their new order.
    def call
      ids = parse!(@raw_ids)
      ordered = ApplicationRecord.transaction do
        # Lock the household's spendable rows (id order, like the ledger) so an
        # archive can't slip in between the set check and the write.
        current = @household.envelopes.spendable.order(:id).lock.to_a
        check_known!(ids)
        raise Stale.new(@household.envelopes.spendable.ordered.ids) unless current.map(&:id).sort == ids.sort

        by_id = current.index_by(&:id)
        ids.each_with_index.map do |id, i|
          envelope = by_id.fetch(id)
          envelope.update_columns(position: i + 1, updated_at: Time.current) unless envelope.position == i + 1
          envelope
        end
      end
      broadcast
      ordered
    end

    private
      def parse!(raw)
        list = Array(raw)
        raise Invalid, "envelope_ids must be a list of envelope ids." unless raw.is_a?(Array) && list.all? { |v| v.to_s.match?(/\A\d+\z/) }
        ids = list.map { |v| v.to_s.to_i }
        raise Invalid, "envelope_ids has the same envelope twice." if ids.uniq.size != ids.size
        ids
      end

      # Every id must be one of THIS household's envelopes (tenancy), and not
      # the piggy. Archived ones are known: that's a stale list, not a bad one.
      def check_known!(ids)
        known = @household.envelopes.where(id: ids).pluck(:id, :kind).to_h
        unknown = ids - known.keys
        raise Invalid, "No such envelope: #{unknown.join(", ")}." if unknown.any?
        raise Invalid, "The piggy bank stays where it is; leave it out of the order." if known.value?("piggy")
      end

      def broadcast
        household = @household
        ActiveRecord.after_all_transactions_commit do
          Turbo::StreamsChannel.broadcast_refresh_to(household, :ledger)
        end
      end
  end
end
