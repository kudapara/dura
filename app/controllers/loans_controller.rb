# Loans from the piggy, on the web (tmp/BRIEF.md S2, N6/N8/N9): the Loans
# screen, asking to borrow, approving or declining, cancelling, skipping a
# month. Every rule lives in the Loans::* services; this only reads params and
# says what happened. Loans exist in real shared households only (N5), so a
# pocket or the sample household has no Loans screen.
class LoansController < ApplicationController
  include LoanScoped

  before_action :set_loan, only: %i[show approve decline cancel skip]
  rescue_from Ledger::Error, with: :loan_error

  def index
    @snapshot = Ledger::Snapshot.new(Current.household)
    loans = Current.household.loans.newest_first.includes(:requested_by, :borrower, :destination_envelope, :household).to_a
    @pending = loans.select(&:pending?)
    @behind, @open = loans.select(&:open?).partition(&:behind?)
    @closed = loans.select(&:closed?)
    @not_taken = loans.select { %w[declined cancelled].include?(it.status) }
  end

  def show
    @events = @loan.events.includes(:actor, :household).to_a
  end

  def new
    prepare_form
  end

  def create
    loan = Loans::Request.call(household: Current.household, user: Current.user, kind: loan_params[:kind],
      principal_cents: Money.parse(loan_params[:amount].to_s), months: whole_number(loan_params[:months]),
      rate_bps: Loan.parse_rate(loan_params[:rate]), purpose: loan_params[:purpose],
      start_on: date_param(loan_params[:start_on]), destination_envelope_id: loan_params[:destination_envelope_id])
    notice = if loan.pending?
      "Asked. Nothing leaves the piggy until another member approves."
    else
      "#{money(loan.principal_cents)} left the piggy. No approval needed: you're the only member."
    end
    redirect_to loan_path(loan), notice: notice, status: :see_other
  end

  def approve
    Loans::Approve.call(loan: @loan, user: Current.user, note: params[:note])
    redirect_to loan_path(@loan), notice: "Approved. #{money(@loan.principal_cents)} left the piggy.", status: :see_other
  end

  def decline
    Loans::Decline.call(loan: @loan, user: Current.user, note: params[:note])
    redirect_to loan_path(@loan), notice: "Declined. Nothing moved.", status: :see_other
  end

  def cancel
    Loans::Cancel.call(loan: @loan, user: Current.user)
    redirect_to loan_path(@loan), notice: "Request cancelled. Nothing moved.", status: :see_other
  end

  def skip
    Loans::Skip.call(loan: @loan, user: Current.user)
    redirect_to loan_path(@loan), notice: "Skipped. The plan ends a month later; the total is the same.", status: :see_other
  end

  private
    def set_loan
      @loan = Current.household.loans.find(params[:id])
    end

    def prepare_form
      @snapshot = Ledger::Snapshot.new(Current.household)
      @values = params[:loan] ? loan_params : {}
      @envelopes = @snapshot.spendable
      @solo = Current.household.memberships.count == 1
    end

    def loan_params
      params.fetch(:loan, {}).permit(:kind, :amount, :months, :rate, :purpose, :start_on, :destination_envelope_id)
    end

    def money(cents) = Current.household.format_money(cents)

    # Request: re-render the form with the message. Anything else: back to
    # the loan with the message on top.
    def loan_error(error)
      if action_name == "create"
        @error = error.message
        prepare_form
        render :new, status: :unprocessable_entity
      else
        redirect_to loan_path(@loan), alert: error.message, status: :see_other
      end
    end
end
