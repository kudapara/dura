module Mukando
  # Which place pays each member how much at the share-out (F5, M21 #3). The
  # ready screen shows this plan and FinaliseShareOut records exactly it, so
  # what members see before finalising is what gets recorded.
  #
  # Lines are paid in order; each from the places that can release money
  # (Book#available_cents: confirmed balance less anything waiting to leave),
  # the largest first (ties: the older place). short_cents is what the places
  # can't cover (finalising refuses while it is above zero).
  class PaymentPlan
    Payment = Data.define(:member, :location, :cents)

    attr_reader :book, :lines

    def initialize(book, lines)
      @book, @lines = book, lines.select { it.net_cents.positive? }
    end

    def payments
      @payments ||= begin
        available = book.group.locations.to_a.to_h { [ it, book.available_cents(it) ] }.select { |_, c| c.positive? }
        lines.flat_map do |line|
          left = line.net_cents
          available.sort_by { |loc, c| [ -c, loc.id ] }.filter_map do |location, cents|
            take = [ cents, left ].min
            next unless take.positive?
            available[location] -= take
            left -= take
            Payment.new(member: line.member, location: location, cents: take)
          end
        end
      end
    end

    def for(member) = payments.select { it.member.id == member.id }
    def planned_cents = payments.sum(&:cents)
    def short_cents = lines.sum(&:net_cents) - planned_cents
    def covered? = short_cents.zero?
  end
end
