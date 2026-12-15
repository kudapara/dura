module Api
  module V1
    # Electronic money swapped for cash and stuffed into envelopes.
    #   { funding_source_id, electronic, cash, splits: [{ envelope_id, amount }],
    #     repayments: [{ loan_id, amount }], note }
    # `cash` defaults to `electronic`; the difference is the exchange cost.
    # `electronic_currency_code` (multi-currency R12): the money arrived in
    # another currency than the envelopes' cash; then `electronic` and `cash`
    # are both required and the entry carries the rate instead of a cost.
    # Splits plus repayments must add up to the cash. `splits` and
    # `repayments` may also be objects keyed by id: { "12": "50.00" }.
    #
    # Repayments (N3) repay piggy loans from this cash-in, in the same
    # transaction (Loans::CashIn): in a shared household its open joint loans,
    # in your private pocket your own personal loans. The table's
    # `loan_repayments_due` lists what's due in that book.
    class CashInsController < HouseholdController
      def create
        source_id = params[:funding_source_id].presence || household.funding_sources.active.first&.id
        raise Api::BadRequest, "Add a funding source first (POST funding_sources)." unless source_id
        electronic = cents_param(:electronic)
        cash = cents_param(:cash) || electronic
        raise ActionController::ParameterMissing.new(:cash) if cash.nil?
        raise ActionController::ParameterMissing.new(:electronic) if params[:electronic_currency_code].present? && electronic.nil?

        repayments = by_id(:repayments, :loan_id) do |id|
          id.to_s.match?(/\A\d+\z/) ? id.to_s : raise(Api::BadRequest, "Each repayment needs a loan_id.")
        end
        splits = if repayments.any? && params[:splits].blank?
          {}
        else
          by_id(:splits, :envelope_id, required: true) { |id| household.envelopes.find(id).id.to_s }
        end
        entry = Loans::CashIn.call(household: household, user: Current.user,
          funding_source_id: household.funding_sources.find(source_id).id, electronic_cents: electronic || cash,
          cash_cents: cash, splits: splits, repayments: repayments, note: params[:note], occurred_at: occurred_at_param,
          electronic_currency_code: params[:electronic_currency_code].presence)
        render_write(entry, extra: repayments.any? ? { repayments: repaid(repayments) } : {})
      end

      private
        # What each repayment paid and what's left on the loan, in the loan's
        # own household's money (a pocket can repay a household's loan).
        def repaid(repayments)
          Loan.where(id: repayments.keys).includes(:household).map do |loan|
            fmt = loan.household.method(:format_money)
            { loan_id: loan.id, label: loan.label, amount_cents: repayments[loan.id.to_s], amount: fmt.(repayments[loan.id.to_s]),
              remaining_cents: loan.remaining_cents, remaining: fmt.(loan.remaining_cents), status: loan.status }
          end
        end

        # A list of { <id_key>, amount } or an object keyed by id, summed per
        # id into { "id" => cents }. The block checks an id and returns it.
        def by_id(key, id_key, required: false)
          raw = required ? params.require(key) : params[key]
          return {} if raw.blank?
          rows = if raw.is_a?(Array)
            raw.map { |r| [ r[id_key], r ] }
          else
            raw.to_unsafe_h.map { |id, v| [ id, v.is_a?(Hash) ? v.with_indifferent_access : { amount: v } ] }
          end
          rows.each_with_object({}) do |(id, row), acc|
            id = yield(id)
            cents = cents_param(:amount, row) or raise(Api::BadRequest, "Each #{key.to_s.singularize} needs an amount.")
            acc[id] = acc.fetch(id, 0) + cents
          end
        end
    end
  end
end
