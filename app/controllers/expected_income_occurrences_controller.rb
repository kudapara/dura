# Linking a cash-in to an expected pay date, or undoing that link. The money
# already moved with the cash-in; this only answers "was it the income I was
# waiting for?".
class ExpectedIncomeOccurrencesController < ApplicationController
  before_action :set_occurrence

  def receive
    entry = Current.household.entries.find(params.require(:entry_id))
    ExpectedIncomes::Match.link(occurrence: @occurrence, entry: entry)
    redirect_to expected_income_path(@occurrence.expected_income),
      notice: "Marked received by the cash-in on #{I18n.l(entry.occurred_at.to_date, format: :short)}.", status: :see_other
  rescue Ledger::Error => e
    redirect_to expected_income_path(@occurrence.expected_income), alert: e.message, status: :see_other
  end

  def unreceive
    ExpectedIncomes::Match.unlink(@occurrence)
    redirect_to expected_income_path(@occurrence.expected_income),
      notice: "Unlinked. The cash-in itself is untouched.", status: :see_other
  end

  private
    def set_occurrence
      @occurrence = Current.household.expected_income_occurrences.find(params[:id])
    end
end
