# The "Learn the table" checklist: six real first actions. Progress is read
# from what the person actually did (any household they belong to), so there
# is nothing to keep in sync. Finishing all six earns the Table ready sticker.
class Tour
  Step = Data.define(:key, :title, :hint)

  STEPS = [
    Step.new(key: "cash_in", title: "Put cash in", hint: "Tell Dura about money you got and split it into envelopes."),
    Step.new(key: "spend", title: "Record a spend", hint: "Take cash out of an envelope for something you bought."),
    Step.new(key: "receipt", title: "Scan a receipt", hint: "Snap one and Dura suggests the envelopes."),
    Step.new(key: "move", title: "Move cash between envelopes", hint: "Short on transport? Borrow from another envelope."),
    Step.new(key: "count", title: "Count an envelope", hint: "Check the real cash matches what Dura expects."),
    Step.new(key: "coach", title: "Ask the coach", hint: "Ask anything about your money.")
  ].freeze

  STICKER = { name: "Table ready", emoji: "🎟️" }.freeze

  # Bumped when the interface changes enough that people who already know Dura
  # should be shown around again (2: the December 2026 redesign). New accounts
  # start on the current version; older ones see the "what moved" tour once.
  VERSION = 2

  def initialize(user)
    @user = user
  end

  attr_reader :user

  def steps = STEPS

  def done?(step) = done_keys.include?(step.key)

  def done_count = done_keys.size

  def complete? = done_count == STEPS.size

  def next_step = STEPS.find { |s| !done?(s) }

  # Show the welcome spotlight once, on the first visit to the table, and only
  # to someone who has done none of the steps yet: it would cover a table the
  # person already knows.
  # The exception is the refresher: after a redesign everyone is shown around
  # once, whatever they have done before.
  def welcome? = user.tour_seen_at.nil? && (done_count.zero? || refresher?)

  # Someone who learned an older Dura and has not seen the current one.
  def refresher? = user.tour_version < VERSION

  # The checklist card: until hidden. Also shown (as the sticker moment) after
  # finishing until the person sticks it on the table.
  def card? = user.tour_dismissed_at.nil?

  def celebrate? = card? && user.tour_completed_at.present?

  # Offer "Put Dura on your home screen" once the person has found their feet:
  # after the welcome, and once the checklist is out of the way or two steps in.
  def install_offer? = !welcome? && !celebrate? && (!card? || done_count >= 2)

  # Records completion once. Returns true only for the call that finished it.
  def finish!
    return false unless complete? && user.tour_completed_at.nil?
    User.where(id: user.id, tour_completed_at: nil).update_all(tour_completed_at: Time.current, updated_at: Time.current).positive?.tap do |won|
      user.reload if won
    end
  end

  def restart!
    user.update!(tour_seen_at: nil, tour_dismissed_at: nil)
  end

  # The spotlight was finished or skipped: it never repeats for this version.
  def seen!
    user.update!(tour_seen_at: user.tour_seen_at || Time.current, tour_version: VERSION)
  end

  private
    def done_keys
      @done_keys ||= begin
        # Real households only: the sample household is pre-filled in the
        # person's name, so its entries would tick everything off.
        # Shared only: an allowance cash-in lands in the pocket automatically.
        real = Household.real.shared.where(id: user.memberships.select(:household_id))
        kinds = Entry.where(household: real, created_by_id: user.id).distinct.pluck(:kind)
        keys = []
        keys << "cash_in" if kinds.include?("cash_in")
        keys << "spend" if kinds.include?("spend")
        keys << "move" if kinds.include?("move")
        keys << "receipt" if ReceiptScan.where(household: real, user_id: user.id).exists?
        keys << "count" if CashCount.where(household: real, counted_by_id: user.id).exists?
        keys << "coach" if CoachMessage.where(household: real, user_id: user.id, role: "user").exists?
        keys
      end
    end
end
