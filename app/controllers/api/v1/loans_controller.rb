module Api
  module V1
    # Loans from the piggy (tmp/BRIEF.md N13): the same Loans::* services the
    # web app uses, so approval, the piggy-cash checks, the fixed total and the
    # privacy rules are identical on every surface. Every write takes an
    # Idempotency-Key (Api::Idempotent). Loans live in real shared households
    # only: in a private pocket or the sample household these are 404s, like
    # allowances.
    #
    #   GET  loans?status=pending|open|behind|closed|declined|cancelled
    #   GET  loans/:id                       the loan with its plan and history
    #   POST loans                           ask to borrow
    #   POST loans/:id/approve|decline|cancel|skip
    #   POST loans/:id/repay                 { amount, from_envelope_id, note, occurred_at }
    #   POST loans/:id/reschedule            { months, start_on }
    #   POST loans/:id/forgive               { amount, note }
    class LoansController < HouseholdController
      STATUSES = %w[pending open behind closed declined cancelled].freeze

      before_action -> { raise ActiveRecord::RecordNotFound unless household.loans? }
      before_action :set_loan, except: %i[index create]

      def index
        loans = household.loans.newest_first.includes(:requested_by, :borrower, :decided_by, :destination_envelope,
          :household, :instalments).to_a
        if (status = params[:status].presence)
          raise Api::BadRequest, "status must be one of #{STATUSES.join(", ")}." unless STATUSES.include?(status)
          loans = status == "behind" ? loans.select(&:behind?) : loans.select { it.status == status }
        end
        render_data(loans.map { |l| serializer.loan(l, viewer: Current.user) }, meta: { count: loans.size })
      end

      def show
        render_loan
      end

      # Pending until another member approves; in a one-member household it
      # is approved and paid out at once (R36). Dura never suggests a rate (L-5).
      def create
        @loan = Loans::Request.call(household: household, user: Current.user, kind: params.require(:kind),
          principal_cents: require_cents!(:amount), months: months_param(required: true), rate_bps: rate_param,
          purpose: params[:purpose], start_on: date_param(:start_on),
          destination_envelope_id: envelope_id_param(:destination_envelope_id))
        render_loan(status: :created)
      end

      def approve
        Loans::Approve.call(loan: @loan, user: Current.user, note: params[:note])
        render_loan
      end

      def decline
        Loans::Decline.call(loan: @loan, user: Current.user, note: params[:note])
        render_loan
      end

      def cancel
        Loans::Cancel.call(loan: @loan, user: Current.user)
        render_loan
      end

      def skip
        Loans::Skip.call(loan: @loan, user: Current.user)
        render_loan
      end

      def reschedule
        Loans::Reschedule.call(loan: @loan, user: Current.user, months: months_param(required: true),
          start_on: date_param(:start_on))
        render_loan
      end

      def forgive
        Loans::Forgive.call(loan: @loan, user: Current.user, amount_cents: require_cents!(:amount), note: params[:note])
        render_loan
      end

      # Omit the amount to repay everything that's due now. A personal loan is
      # repaid by its borrower from their private pocket (from_envelope_id is
      # a pocket envelope; default: the pocket's first); the answer shows the
      # household side only.
      def repay
        amount = cents_param(:amount) || @loan.schedule.due_cents
        raise Api::BadRequest, "Nothing is due now. Send an amount to pay ahead." unless amount.positive? || !@loan.open?
        from = @loan.joint? ? envelope_id_param(:from_envelope_id) : params[:from_envelope_id].presence
        entry = Loans::Repay.call(loan: @loan, user: Current.user, amount_cents: amount,
          from_envelope_id: from, note: params[:note], occurred_at: occurred_at_param)
        render_write(entry, extra: { loan: fresh_serializer.loan(@loan.reload, viewer: Current.user, detail: true) })
      end

      private
        def set_loan
          @loan = household.loans.find(params[:id])
        end

        def render_loan(status: :ok)
          render_data(fresh_serializer.loan(@loan.reload, viewer: Current.user, detail: true), status: status)
        end

        def months_param(required: false)
          raw = required ? params.require(:months) : params[:months]
          return nil if raw.nil?
          return raw if raw.is_a?(Integer)
          raise Api::BadRequest, "months must be a whole number." unless raw.to_s.match?(/\A\d{1,3}\z/)
          raw.to_i
        end

        # `rate` is a flat percentage over the whole loan ("10", 2.5, "12.75%");
        # `rate_bps` the same in basis points. Absent means 0%.
        def rate_param
          if (bps = params[:rate_bps]).present?
            raise Api::BadRequest, "rate_bps must be a whole number." unless bps.to_s.match?(/\A\d+\z/)
            return bps.to_i
          end
          raw = params[:rate]
          return 0 if raw.blank?
          return (raw * 100).round if raw.is_a?(Numeric)
          Loan.parse_rate(raw) || raise(Api::BadRequest, "rate must be a percentage like 10 or 2.5.")
        end

        def date_param(key)
          raw = params[key].presence or return nil
          Date.iso8601(raw.to_s)
        rescue Date::Error
          raise Api::BadRequest, "#{key} must be a date like 2026-11-01."
        end
    end
  end
end
