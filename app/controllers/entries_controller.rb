class EntriesController < ApplicationController
  PER_PAGE = 25

  before_action :set_entry, only: %i[show edit update reverse]

  def index
    @page = [ params[:page].to_i, 1 ].max
    @filters = params.permit(:envelope_id, :kind, :member, :month, :undone).to_h.compact_blank
    scope = filtered(Current.household.entries)
      .includes(:created_by, :postings, :spend, { reversed_entry: [ :postings, :spend, { cash_in: :funding_source } ] },
        { cash_in: :funding_source }, receipt_attachment: :blob)
      .newest_first.offset((@page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
    @more = scope.size > PER_PAGE
    @entries = scope.first(PER_PAGE)
    @envelopes = Current.household.envelopes.index_by(&:id)
    @members = Current.household.users.order(:id)
    render :page if turbo_frame_request? && @page > 1
  end

  def show
    @envelopes = Current.household.envelopes.index_by(&:id)
  end

  def edit
    raise ActiveRecord::RecordNotFound unless @entry.kind == "spend" && @entry.reversible?
    @amount = Money.to_input(@entry.spend.amount_cents)
  end

  # Editing a spend amount = reverse + re-create in one service call.
  def update
    raise ActiveRecord::RecordNotFound unless @entry.kind == "spend" && @entry.reversible?
    entry = Ledger::ReviseSpend.call(household: Current.household, user: Current.user, entry_id: @entry.id,
      amount_cents: Money.parse(params.dig(:entry, :amount)), note: params.dig(:entry, :note))
    Ledger::Broadcaster.new(Current.household, actor: Current.user).broadcast
    render_ledger_success(entry, effects: [ [ "sfx", 0, "paper" ], [ "toast", 0, "Spend updated" ] ])
  rescue Ledger::Error => e
    @error = e.message
    @amount = params.dig(:entry, :amount)
    render :edit, status: :unprocessable_entity
  end

  def reverse
    Ledger::Reverse.call(household: Current.household, user: Current.user, entry_id: @entry.id)
    respond_to do |format|
      format.turbo_stream do
        @snapshot = Ledger::Snapshot.new(Current.household)
        @effects = [ [ "sfx", 0, "thud" ], [ "toast", 0, "Undone. Balances updated." ] ]
        @removed = @entry
        render "shared/ledger_success"
      end
      format.html { redirect_back_or_to entries_path, notice: "Undone. Balances updated." }
    end
  rescue Ledger::Error => e
    redirect_back_or_to entries_path, alert: e.message
  end

  private
    def set_entry
      @entry = Current.household.entries.find(params[:id])
    end

    def filtered(scope)
      scope = scope.live unless @filters["undone"] == "1"
      scope = scope.where(kind: @filters["kind"]) if @filters["kind"].in?(Entry::KINDS)
      if @filters["member"]
        scope = scope.where(created_by_id: Current.household.memberships.where(user_id: @filters["member"]).select(:user_id))
      end
      if @filters["envelope_id"]
        envelope = Current.household.envelopes.find(@filters["envelope_id"])
        scope = scope.where(id: Current.household.entries_touching(envelope).select(:id))
      end
      if @filters["month"].to_s.match?(/\A\d{4}-\d{2}\z/)
        y, m = @filters["month"].split("-").map(&:to_i)
        zone = Current.household.zone
        scope = scope.where(occurred_at: Current.household.month_range(zone.local(y, m, Current.household.month_start_day) + 1.hour))
      end
      scope
    end
end
