class EntriesController < ApplicationController
  PER_PAGE = 25

  before_action :set_entry, only: %i[show edit update reverse]

  def index
    @page = [ params[:page].to_i, 1 ].max
    @filters = params.permit(:envelope_id, :kind, :member, :month, :undone, :q).to_h.compact_blank
    scope = filtered(Current.household.entries)
      .includes(:created_by, :postings, :spend, { reversed_entry: [ :postings, :spend, { cash_in: :funding_source } ] },
        { cash_in: :funding_source }, receipts_attachments: :blob)
      .newest_first.offset((@page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
    @more = scope.size > PER_PAGE
    @entries = scope.first(PER_PAGE)
    @envelopes = Current.household.envelopes.index_by(&:id)
    @members = Current.household.users.order(:id)
    render :page if turbo_frame_request? && @page > 1
  end

  def show
    @envelopes = Current.household.envelopes.index_by(&:id)
    @purchase_lines = @entry.purchase_lines.includes(:product).order(:id).to_a
  end

  def edit
    raise ActiveRecord::RecordNotFound unless editable?
    @amount = Money.to_input(@entry.spend.amount_cents) if @entry.kind == "spend"
  end

  # A spend's amount and note are revised together (reverse + re-record). A
  # move, settle or write-off has no amount to revise, so only its note is
  # corrected, in place, with an audit row of who changed it and what it said.
  def update
    raise ActiveRecord::RecordNotFound unless editable?
    if @entry.kind == "spend"
      entry = Ledger::ReviseSpend.call(household: Current.household, user: Current.user, entry_id: @entry.id,
        amount_cents: Money.parse(params.dig(:entry, :amount)), note: params.dig(:entry, :note))
      Ledger::Broadcaster.new(Current.household, actor: Current.user).broadcast
      render_ledger_success(entry, effects: [ [ "sfx", 0, "tap" ], [ "toast", 0, "Spend updated" ] ])
    else
      entry = Ledger::EditNote.call(household: Current.household, user: Current.user, entry_id: @entry.id,
        note: params.dig(:entry, :note))
      render_ledger_success(entry, effects: [ [ "sfx", 0, "tap" ], [ "toast", 0, "Note updated" ] ])
    end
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
        @effects = [ [ "sfx", 0, "close" ], [ "toast", 0, "Undone. Balances updated." ] ]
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

    # The spend pencil revises an amount; the other kinds only have a note.
    def editable?
      @entry.kind == "spend" ? @entry.reversible? : @entry.note_editable?
    end

    def filtered(scope)
      scope = scope.live unless @filters["undone"] == "1"
      scope = scope.where(kind: @filters["kind"]) if @filters["kind"].in?(Entry::KINDS)
      if @filters["q"].present?
        scope = scope.where("entries.note ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(@filters["q"].to_s.strip)}%")
      end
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
