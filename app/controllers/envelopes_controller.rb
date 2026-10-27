class EnvelopesController < ApplicationController
  before_action :set_envelope, only: %i[show edit update destroy]

  def show
    @snapshot = Ledger::Snapshot.new(Current.household)
    @entries = Current.household.entries_touching(@envelope).live.includes(:postings, :spend, :created_by, cash_in: :funding_source, receipt_attachment: :blob)
      .newest_first.limit(10)
    @envelopes = Current.household.envelopes.index_by(&:id)
  end

  def new
    count = Current.household.envelopes.spendable.count
    @envelope = Current.household.envelopes.new(emoji: "✉️", color: Envelope::COLORS[count % Envelope::COLORS.size])
  end

  def create
    @envelope = Current.household.envelopes.new(envelope_params)
    if @envelope.save
      redirect_to root_path, notice: "#{@envelope.name} is on the table."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @envelope.update(envelope_params)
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

    def envelope_params
      permitted = params.expect(envelope: %i[name emoji color monthly_budget envelope_group_id])
      budget = permitted.delete(:monthly_budget)
      permitted[:monthly_budget_cents] = Money.parse(budget) || 0 unless budget.nil?
      # Optional group: one of this household's (another's id is a 404), or none.
      if permitted.key?(:envelope_group_id)
        group_id = permitted.delete(:envelope_group_id).presence
        permitted[:envelope_group_id] = group_id && Current.household.envelope_groups.find(group_id).id
      end
      permitted
    end
end
