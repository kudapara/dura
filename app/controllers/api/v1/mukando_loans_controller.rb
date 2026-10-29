module Api
  module V1
    # Pool loans (R26, R40; Legal C-1, C-11). Read only: the keeper records a
    # loan and its repayments through POST mukando/groups/:id/entries
    # (kind=loan / kind=repayment), and the borrower confirms it.
    #
    #   GET mukando/groups/:id/loans[?state=pending|open|repaid|void]
    #   GET mukando/groups/:id/loans/:lid     the loan with its entries
    class MukandoLoansController < MukandoController
      STATES = %w[pending open repaid void].freeze

      before_action :set_group

      def index
        loans = group.loans.includes(:cycle, entries: :confirmations, borrower_member: :user).order(id: :desc).to_a
        if (state = params[:state].presence)
          raise Api::BadRequest, "state must be one of #{STATES.join(", ")}." unless STATES.include?(state)
          loans = loans.select { it.state == state }
        end
        render_data(loans.map { serializer.loan(it) }, meta: { count: loans.size })
      end

      def show
        loan = group.loans.includes(entries: { confirmations: :member }).find(params[:id])
        entries = loan.entries.reject(&:reversal?).sort_by { [ it.occurred_on, it.id ] }
        render_data(serializer.loan(loan).merge(entries: entries.map { serializer.entry(it) }))
      end
    end
  end
end
