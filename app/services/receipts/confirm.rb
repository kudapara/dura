module Receipts
  # Turns a reviewed ReceiptScan into spends: one spend per envelope, so each
  # envelope is deducted once with a note listing what was bought. Runs in one
  # transaction with the scan row locked, so a double tap (or two partners
  # confirming at once) records it exactly once.
  class Confirm
    Line = Data.define(:name, :amount_cents, :envelope_id)

    def self.call(...) = new(...).call

    # lines: [{ name:, amount:, envelope_id: }] as submitted from the review
    # screen. paid_with: an envelope id whose cash was handed over for every
    # line, or blank for "each envelope pays for its own lines".
    def initialize(scan:, user:, lines:, paid_with: nil)
      @scan = scan
      @household = scan.household
      @user = user
      @lines = lines
      @paid_with = paid_with.presence
    end

    def call
      entries = []
      ApplicationRecord.transaction do
        @scan.lock!
        raise Ledger::Error, "This receipt was already recorded." if @scan.confirmed?
        raise Ledger::Error, "This receipt was discarded." if @scan.discarded?

        lines = parse_lines
        allocation = lines.select(&:envelope_id).group_by(&:envelope_id)
        raise Ledger::Error, "Pick an envelope for at least one line." if allocation.empty?

        replace_items(lines)
        allocation.each do |envelope_id, rows|
          total = rows.sum(&:amount_cents)
          raise Ledger::Error, "#{envelope_name(envelope_id)} would be deducted #{@household.format_money(total)}. Fix the amounts first." unless total.positive?
          entries << Ledger::RecordSpend.call(
            household: @household, user: @user, budget_envelope_id: envelope_id,
            cash_envelope_id: @paid_with || envelope_id, amount_cents: total,
            note: note_for(rows), occurred_at: occurred_at, receipt_scan: @scan
          )
        end
        @scan.update!(status: "confirmed", confirmed_at: Time.current)
      end
      record_purchase_lines
      tick_shopping_lists
      entries
    end

    private
      # Tick shopping-list items this receipt clearly names. Best effort and
      # after the commit: the receipt is recorded whatever happens here.
      def tick_shopping_lists
        Groceries::TickFromReceipt.call(scan: @scan, user: @user)
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { receipt_scan_id: @scan.id })
      end

      # What was bought, line by line, for the household's catalogue. Best
      # effort and after the commit, like the ticking: the money is recorded
      # whatever happens here, and Catalogue::Backfill picks up a miss.
      def record_purchase_lines
        Catalogue::RecordReceipt.call(@scan)
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { receipt_scan_id: @scan.id })
      end

      def envelopes
        @envelopes ||= @household.envelopes.spendable.index_by(&:id)
      end

      def envelope_name(id) = envelopes[id]&.name || "That envelope"

      def parse_lines
        lines = Array(@lines).filter_map do |raw|
          raw = raw.to_h.with_indifferent_access
          name = raw[:name].to_s.squish.first(80)
          amount = Money.parse(raw[:amount].to_s)
          next if name.blank? && amount.to_i.zero?
          raise Ledger::Error, "Every line needs a name." if name.blank?
          raise Ledger::Error, "#{name} needs an amount." unless amount.is_a?(Integer) && !amount.zero?
          envelope_id = raw[:envelope_id].presence&.to_i
          raise Ledger::Error, "Pick an envelope for #{name}." if envelope_id && !envelopes.key?(envelope_id)
          Line.new(name: name, amount_cents: amount, envelope_id: envelope_id)
        end
        raise Ledger::Error, "Add at least one line." if lines.empty?
        if @paid_with && !envelopes.key?(@paid_with.to_i)
          raise Ledger::Error, "Pick whose cash paid for it."
        end
        @paid_with = @paid_with&.to_i
        lines
      end

      # Keep what was actually recorded: the envelope choices become hints the
      # Reader uses for this household's next receipt.
      # A line the person left as the reader named it keeps the
      # reader's description (product, quantity, size); a renamed or added
      # line has none and is read from its name.
      def replace_items(lines)
        read = @scan.items.to_a.group_by(&:name)
        @scan.items.delete_all
        lines.each_with_index do |line, i|
          was = read[line.name]&.shift
          @scan.items.create!(name: line.name, amount_cents: line.amount_cents, envelope_id: line.envelope_id, position: i,
            product_name: was&.product_name, quantity: was&.quantity, size: was&.size)
        end
      end

      def note_for(rows)
        names = rows.map(&:name).tally.map { |name, n| n > 1 ? "#{name} x#{n}" : name }.join(", ")
        [ @scan.merchant.presence, names ].compact.join(": ").truncate(500)
      end

      def occurred_at
        date = @scan.purchased_on
        return Time.current if date.nil? || date >= @household.today
        @household.zone.local(date.year, date.month, date.day, 12)
      end
  end
end
