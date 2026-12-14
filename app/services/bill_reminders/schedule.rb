module BillReminders
  # Which nudges are due for one person in one household today. Pure date
  # maths in the household's own time zone: the person's "how early" setting,
  # the day before and the day itself.
  #
  # A due date that is paid (or skipped) gets no nudge, and neither does an
  # archived bill's.
  #
  # By default a person is nudged only for the bills they are responsible
  # for (Bill#responsible_user_ids: a bill shared by everyone is everyone's,
  # so existing bills nudge everyone as before). Membership#bill_reminder_scope
  # "all" asks for every bill in the household.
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
      member_ids = @household.memberships.order(:user_id).pluck(:user_id)
      everything = @household.memberships.find_by(user_id: @user.id)&.bill_reminder_scope == "all"
      @household.bill_occurrences.includes(bill: :shares).where(due_on: @on..(@on + offsets.max)).ordered.filter_map do |occurrence|
        next if occurrence.bill.nil? || occurrence.bill.archived?
        next unless occurrence.open?
        next unless everything || occurrence.bill.responsible_user_ids(member_ids).include?(@user.id)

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
