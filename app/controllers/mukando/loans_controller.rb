# Pool loans (R26, R40, R45–R48; Legal C-1, C-11): every loan of the group
# and one loan's page. Money lent, amount paid to the borrower and the flat
# rate always together (L-1), the APR, and above 5% a year Legal's P2
# warning. Words stay factual: what was lent, what is left, by when.
module Mukando
  class LoansController < BaseController
    before_action :set_group

    def index
      @loans = group.loans.includes(:entries, :cycle, borrower_member: :user).order(id: :desc).to_a
      @keeper = group.keeper_member_id == me.id
    end

    def show
      @loan = group.loans.includes(entries: :confirmations).find(params[:id])
      @keeper = group.keeper_member_id == me.id
      @entries = @loan.entries.reject(&:reversal?).sort_by { [ it.occurred_on, it.id ] }
    end
  end
end
