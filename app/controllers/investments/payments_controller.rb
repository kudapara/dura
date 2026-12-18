module Investments
  # "Record a payment" on an investment: how much went toward it, any extra
  # costs, and the envelope it left. Opens as a sheet over the investment's
  # page; a refusal re-renders the form with the service's message.
  class PaymentsController < ApplicationController
    before_action :set_investment
    rescue_from Ledger::Error, with: :form_error

    def new
      prepare_form
    end

    def create
      principal = payment_params[:amount].to_s.strip.empty? ? 0 : Money.parse(payment_params[:amount].to_s)
      raise Ledger::Error, "The amount must be a number." if principal.nil?
      Investments::Pay.call(investment: @investment, user: Current.user, envelope_id: payment_params[:envelope_id],
        principal_cents: principal, charges: charge_lines, note: payment_params[:note], occurred_at: occurred_at)
      summary = @investment.summary
      notice = if summary.paid_up? then "Recorded. #{@investment.name} is paid in full."
      elsif summary.priced? then "Recorded. #{@investment.format_money(summary.remaining_cents)} left on #{@investment.name}."
      else "Recorded. #{@investment.format_money(summary.paid_cents)} put into #{@investment.name} so far."
      end
      redirect_to investment_path(@investment), notice: notice, status: :see_other
    end

    private
      def set_investment
        @investment = Current.household.investments.find(params[:investment_id])
      end

      def payment_params
        params.fetch(:payment, {}).permit(:amount, :envelope_id, :note, :date, :new_charge_name, :new_charge_category,
          :new_charge_amount, charges: {})
      end

      # charges[<type id>] = amount for the household's cost types, plus one
      # line for a cost typed by name.
      def charge_lines
        lines = (payment_params[:charges] || {}).to_h.filter_map do |id, amount|
          next if amount.to_s.strip.empty?
          { charge_type_id: id, amount_cents: Money.parse(amount.to_s) || -1 }
        end
        if payment_params[:new_charge_amount].to_s.strip.present? || payment_params[:new_charge_name].to_s.strip.present?
          lines << { name: payment_params[:new_charge_name], category: payment_params[:new_charge_category],
            amount_cents: Money.parse(payment_params[:new_charge_amount].to_s) || -1 }
        end
        lines
      end

      # A date in the past is recorded at noon that day, household time;
      # today (or nothing) is recorded as now.
      def occurred_at
        date = Date.iso8601(payment_params[:date].to_s)
        raise Ledger::Error, "The date can't be in the future." if date > Current.household.today
        date == Current.household.today ? nil : Current.household.zone.local(date.year, date.month, date.day, 12)
      rescue Date::Error
        nil
      end

      def form_error(error)
        @error = error.message
        prepare_form
        render :new, status: :unprocessable_entity
      end

      def prepare_form
        @values = payment_params
        @snapshot = Ledger::Snapshot.new(Current.household)
        @envelopes = @snapshot.spendable.select { it.currency_code == @investment.currency_code }
        @summary = @investment.summary
        types = ChargeType.for(Current.household).active.to_a
        last = @summary.payments.find { it.charges.any? }
        usual_ids = last ? last.charges.map(&:charge_type_id) : types.first(2).map(&:id)
        filled_ids = (@values[:charges] || {}).to_h.select { |_, v| v.present? }.keys.map(&:to_i)
        @usual, @others = types.partition { (usual_ids + filled_ids).include?(it.id) }
        @selected_envelope_id = @values[:envelope_id].presence || @investment.envelope_id || @summary.payments.first&.envelope_id
      end
  end
end
