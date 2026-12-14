class EnvelopesController < ApplicationController
  GOAL_KEYS = %i[goal goal_name goal_due_on].freeze
  before_action :set_envelope, only: %i[show edit update destroy]

  def show
    @snapshot = Ledger::Snapshot.new(Current.household)
    @entries = Current.household.entries_touching(@envelope).live.includes(:postings, :spend, :created_by, :exchange, cash_in: :funding_source, receipts_attachments: :blob)
      .newest_first.limit(10)
    @envelopes = Current.household.envelopes.index_by(&:id)
    @months = spending_by_month(@envelope, 6) unless @envelope.piggy?
  end

  def new
    count = Current.household.envelopes.spendable.count
    @envelope = Current.household.envelopes.new(emoji: "✉️", color: Envelope::COLORS[count % Envelope::COLORS.size],
      currency_code: Current.household.currency_code)
  end

  def create
    attrs = envelope_params
    @envelope = Current.household.envelopes.new(attrs.except(*GOAL_KEYS))
    if @envelope.save && apply_goal(attrs)
      redirect_to root_path, notice: "#{@envelope.name} is on the table."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    attrs = envelope_params
    if @envelope.update(attrs.except(*GOAL_KEYS)) && apply_goal(attrs)
      redirect_to root_path, notice: "#{@envelope.name} saved."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # Archive (PRD F13): only at a zero balance; history stays in Activity.
  def destroy
    @envelope.archive!
    redirect_to root_path, notice: "#{@envelope.name} archived. Its history stays in Activity.", status: :see_other
  rescue Ledger::Error => e
    redirect_to edit_envelope_path(@envelope), alert: e.message, status: :see_other
  end

  private
    def set_envelope
      @envelope = Current.household.envelopes.find(params[:id])
    end

    # Goal fields are optional on the form; when any arrive, Goals::Set owns the
    # write (one goal per envelope, milestone reset). False means it refused and
    # left its errors on the envelope for the form to show.
    def apply_goal(attrs)
      goal = attrs.slice(*GOAL_KEYS).to_h.symbolize_keys
      return true if goal.empty?

      Goals::Set.call(@envelope,
        name: goal.key?(:goal_name) ? goal[:goal_name] : @envelope.goal_name,
        target_cents: goal.key?(:goal) ? (Money.parse(goal[:goal]) || 0) : @envelope.goal_cents,
        due_on: goal.key?(:goal_due_on) ? goal[:goal_due_on] : @envelope.goal_due_on)
      if @envelope.errors.empty?
        Gamification::EvaluateJob.perform_later(Current.household.id)
        true
      else
        false
      end
    end

    def envelope_params
      permitted = params.expect(envelope: %i[name emoji color monthly_budget envelope_group_id owner_id goal goal_name goal_due_on currency_code])
      # Optional keeper: a member of this household (Envelope validates it), or "" for everyone's.
      permitted[:owner_id] = permitted[:owner_id].presence if permitted.key?(:owner_id)
      budget = permitted.delete(:monthly_budget)
      permitted[:monthly_budget_cents] = Money.parse(budget) || 0 unless budget.nil?
      # Optional group: one of this household's (another's id is a 404), or none.
      if permitted.key?(:envelope_group_id)
        group_id = permitted.delete(:envelope_group_id).presence
        permitted[:envelope_group_id] = group_id && Current.household.envelope_groups.find(group_id).id
      end
      permitted
    end

    # The last n budget months, oldest first: [range start, cents spent].
    def spending_by_month(envelope, n)
      ranges = (0...n).map { |i| Current.household.month_range(i.months.ago) }.reverse
      spends = Current.household.spends.joins(:entry)
        .where(budget_envelope_id: envelope.id, entries: { voided_at: nil, occurred_at: ranges.first.begin...ranges.last.end })
        .pluck("entries.occurred_at", :amount_cents)
      ranges.map { |r| [ r.begin, spends.sum { |at, c| r.cover?(at) ? c : 0 } ] }
    end
end
