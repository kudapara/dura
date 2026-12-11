module BillReminders
  # Which nudges are due for one person in one household today. Pure date
  # maths in the household's own time zone: the person's "how early" setting,
  # the day before and the day itself.
  #
  # A due date that is paid (or skipped) gets no nudge, and neither does an
  # archived bill's.
  class Schedule
    Nudge = Struct.new(:occurrence, :kind, keyword_init: true)

    def self.due_for(household, user, on: household.today)
      new(household, user, on).due
    end

    def initialize(household, user, on)
      @household = household
      @user = user
      @on = on.to_date
    end

    def due
      offsets = @user.reminder_offsets
      return [] if offsets.empty?

      Bills::Occurrences.ensure_for(@household, from: @on, to: @on + offsets.max)
      @household.bill_occurrences.includes(:bill).where(due_on: @on..(@on + offsets.max)).ordered.filter_map do |occurrence|
        next if occurrence.bill.nil? || occurrence.bill.archived?
        next unless occurrence.open?

        kind = kind_for((occurrence.due_on - @on).to_i, offsets)
        Nudge.new(occurrence: occurrence, kind: kind) if kind
      end
    end

    private
      def kind_for(offset, offsets)
        return "day" if offset.zero?
        return "one_day" if offset == 1
        "early" if offset == offsets.max
      end
  end
end
