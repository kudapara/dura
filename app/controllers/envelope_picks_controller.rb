# Record spend and Move from the table: a short sheet that picks the envelope,
# then hands over to the envelope's own spend or move form. (The one-sheet
# spend with a keypad replaces this later.)
class EnvelopePicksController < ApplicationController
  KINDS = %w[spend move].freeze

  def show
    @kind = KINDS.include?(params[:kind]) ? params[:kind] : "spend"
    @snapshot = Ledger::Snapshot.new(Current.household)
    @envelopes = @kind == "spend" ? @snapshot.spendable : @snapshot.envelopes
  end
end
