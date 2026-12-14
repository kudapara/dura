module Goals
  # Who put in what toward one envelope's savings goal, read from the ledger in
  # one grouped query (nothing is stored twice). The rule:
  #
  #   * Only postings to this envelope, from entries that were neither undone
  #     nor are an undo (an undone entry and its mirror cancel exactly, so
  #     leaving both out keeps the sums true).
  #   * Counted from the start of goal_set_on in the household's time zone.
  #     Everything before that is "already there": cash the envelope held
  #     when the goal was set (or last changed; Goals::Set restarts the line).
  #   * Moves and cash-ins are people's money. Each one belongs to the member
  #     it is attributed to (entries.attributed_to_id), or else to the member
  #     who recorded it. Money taken out by a move counts against that same
  #     member, so each figure is net.
  #   * Spends paid from the envelope and settles (IOUs squared up) are the
  #     household's, shown on their own line instead of charged to one person.
  #   * Cash-count corrections, loans and write-offs are "other".
  #
  # already_there + every member + spent + other == the envelope's balance.
  class Contributions
    MEMBER_KINDS = %w[move cash_in].freeze
    SPENT_KINDS = %w[spend settle].freeze
    # Stable per member: the nth person to join gets the nth colour. Keys of
    # Envelope::HEX, so they follow the brand palette in light and dark.
    COLORS = %w[teal clay plum green rose blue].freeze
    FORMER_COLOR = "slate".freeze
    # A pace measured over fewer days than this says nothing yet.
    MIN_PACE_DAYS = 7

    Member = Data.define(:user_id, :name, :cents, :color, :current) do
      def former? = !current
      def hex = Envelope::HEX.fetch(color)
    end

    attr_reader :envelope, :household, :today

    def initialize(envelope, today: nil)
      @envelope = envelope
      @household = envelope.household
      @today = today || household.today
    end

    def progress = @progress ||= Goals::Progress.new(envelope, today: today)

    # Every current member (zero or not), then anyone who has since left but
    # still has money in the goal, in join order.
    def members
      @members ||= begin
        totals = buckets.fetch(:members, {})
        current = memberships.map(&:user)
        rows = current.each_with_index.map do |user, i|
          Member.new(user_id: user.id, name: user.display_name, cents: totals.fetch(user.id, 0), color: COLORS[i % COLORS.size], current: true)
        end
        gone = totals.keys - current.map(&:id)
        rows + User.where(id: gone).order(:id).filter_map do |user|
          next if totals[user.id].zero?
          Member.new(user_id: user.id, name: user.display_name, cents: totals[user.id], color: FORMER_COLOR, current: false)
        end
      end
    end

    def already_there_cents = buckets.fetch(:before, 0)
    def spent_cents = buckets.fetch(:spent, 0)
    def other_cents = buckets.fetch(:other, 0)
    def counted_since = envelope.goal_set_on

    # A breakdown only says something when more than one person could have
    # put money in: never in a private pocket or a one-person household.
    def breakdown?
      progress.goal? && (memberships.size > 1 || members.any?(&:former?))
    end

    # The bar split into one segment per member: each member's share of what
    # is saved, in proportion to what they put in (members who are net
    # negative put nothing in the bar). Money that was already there gets its
    # own segment. The segments add up to the bar's percent.
    def segments
      parts = members.select { |m| m.cents.positive? }.map { |m| [ m, m.cents ] }
      parts << [ :already_there, already_there_cents ] if already_there_cents.positive?
      total = parts.sum(&:last)
      return [] if total.zero? || progress.percent.zero?
      parts.map { |who, cents| [ who, (progress.percent * cents.to_f / total).round(2) ] }
    end

    # Net change since the goal was set, per day, and when that pace lands on
    # the target. nil when reached, too early to tell, or going nowhere.
    def gained_cents = progress.saved_cents - [ already_there_cents, 0 ].max

    def projected_on
      return nil if !progress.goal? || progress.reached? || counted_since.nil?
      days = (today - counted_since).to_i
      return nil if days < MIN_PACE_DAYS || !gained_cents.positive?
      today + (progress.remaining_cents * days.to_f / gained_cents).ceil
    end

    def projected_month = projected_on&.beginning_of_month

    private
      def memberships
        @memberships ||= household.memberships.includes(:user).order(:id).to_a
      end

      # { before: cents, spent: cents, other: cents, members: { user_id => cents } }
      def buckets
        @buckets ||= begin
          start = counted_since && household.zone.local(counted_since.year, counted_since.month, counted_since.day)
          bucket = Arel.sql(ApplicationRecord.sanitize_sql_array([ <<~SQL.squish, start, MEMBER_KINDS, SPENT_KINDS ]))
            CASE WHEN entries.occurred_at < ? THEN 'before'
                 WHEN entries.kind IN (?) THEN 'members'
                 WHEN entries.kind IN (?) THEN 'spent'
                 ELSE 'other' END
          SQL
          who = Arel.sql(ApplicationRecord.sanitize_sql_array([ <<~SQL.squish, MEMBER_KINDS ]))
            CASE WHEN entries.kind IN (?) THEN COALESCE(entries.attributed_to_id, entries.created_by_id) END
          SQL
          rows = household.postings.joins(:entry)
            .where(account_type: "Envelope", account_id: envelope.id.to_s)
            .where(entries: { voided_at: nil, reversed_entry_id: nil })
            .group(bucket, who).pluck(bucket, who, Arel.sql("SUM(postings.amount_cents)"))
          rows.each_with_object({}) do |(name, user_id, cents), acc|
            if name == "members"
              (acc[:members] ||= Hash.new(0))[user_id] += cents.to_i
            else
              acc[name.to_sym] = acc.fetch(name.to_sym, 0) + cents.to_i
            end
          end
        end
      end
  end
end
