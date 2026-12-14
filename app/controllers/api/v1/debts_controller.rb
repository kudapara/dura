module Api
  module V1
    # Debts owed outside Dura (docs/api.md, "Paying off debt"): the same
    # Debts::* services as the web. A debt is a record of what was agreed, so
    # nothing here moves money, except a payment sent with record_spend_from,
    # which also records an ordinary spend (Ledger::RecordSpend).
    #
    #   GET    debts?status=active|paid_off|archived|all     (default active)
    #   GET    debts/:id                                     with history
    #   POST   debts                                         add
    #   PATCH  debts/:id                                     details (not the balance)
    #   DELETE debts/:id                                     archive
    #   POST   debts/:id/pay       { amount, note, record_spend_from }
    #   POST   debts/:id/correct   { balance, note }
    #   POST   debts/:id/paid_off | reopen
    class DebtsController < HouseholdController
      STATUSES = %w[active paid_off archived all].freeze

      before_action :set_debt, except: %i[index create]

      def index
        status = params[:status].presence || "active"
        raise Api::BadRequest, "status must be one of #{STATUSES.join(", ")}." unless STATUSES.include?(status)
        debts = household.debts.ordered
        debts = debts.where(status: status) unless status == "all"
        render_data(debts.map { serializer.debt(it) }, meta: { count: debts.size })
      end

      def show = render_debt

      def create
        @debt = Debts::Add.call(household: household, user: Current.user, attributes: debt_attributes(create: true))
        render_debt(status: :created)
      end

      def update
        Debts::Edit.call(debt: @debt, user: Current.user, attributes: debt_attributes)
        render_debt
      end

      def destroy
        Debts::Close.call(debt: @debt, user: Current.user, as: "archived")
        render_debt
      end

      # Like any write when it also recorded a spend (201, entry and
      # envelopes, plus debt); otherwise 200 with the debt.
      def pay
        event = Debts::Pay.call(debt: @debt, user: Current.user, amount_cents: require_cents!(:amount), note: params[:note],
          record_spend_from: envelope_id_param(:record_spend_from))
        @debt.reload
        if event.entry
          render_write(event.entry, extra: { debt: fresh_serializer.debt(@debt, detail: true) })
        else
          render_debt
        end
      end

      def correct
        Debts::CorrectBalance.call(debt: @debt, user: Current.user, balance_cents: require_cents!(:balance), note: params[:note])
        render_debt
      end

      def paid_off
        Debts::Close.call(debt: @debt, user: Current.user, as: "paid_off")
        render_debt
      end

      def reopen
        Debts::Reopen.call(debt: @debt, user: Current.user)
        render_debt
      end

      private
        def set_debt
          @debt = household.debts.find(params[:id])
        end

        def render_debt(status: :ok)
          render_data(serializer.debt(@debt.reload, detail: true), status: status)
        end

        # rate: percent a year ("24.5"), or rate_bps. Amounts as units or *_cents.
        def debt_attributes(create: false)
          attrs = {}
          attrs[:name] = create ? params.require(:name) : params[:name] if create || params.key?(:name)
          attrs[:kind] = params[:kind] if params.key?(:kind)
          attrs[:lender] = params[:lender] if params.key?(:lender)
          attrs[:note] = params[:note] if params.key?(:note)
          attrs[:due_day] = params[:due_day] if params.key?(:due_day)
          attrs[:balance_cents] = require_cents!(:balance) if create
          minimum = cents_param(:minimum_payment)
          attrs[:minimum_payment_cents] = minimum unless minimum.nil?
          if params.key?(:rate_bps)
            attrs[:rate_bps] = Integer(params[:rate_bps].to_s, exception: false) || raise(Api::BadRequest, "rate_bps must be a whole number.")
          elsif params.key?(:rate)
            attrs[:rate_bps] = Loan.parse_rate(params[:rate]) || raise(Api::BadRequest, "rate must be a percent a year, like 24.5.")
          end
          attrs
        end
    end
  end
end
