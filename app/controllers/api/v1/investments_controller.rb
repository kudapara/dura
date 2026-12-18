module Api
  module V1
    # Investments (docs/api.md, "Investments"): things the household pays
    # into and keeps. The same model and service as the web. An investment is
    # a record; only `pay` moves money, as one ledger entry out of an envelope.
    #
    #   GET    investments?status=active|archived|all        (default active)
    #   GET    investments/:id                               with payments and cost totals
    #   POST   investments                                   add
    #   PATCH  investments/:id                               details
    #   DELETE investments/:id                               archive
    #   POST   investments/:id/reopen
    #   POST   investments/:id/pay   { amount, envelope_id, charges: [ { charge_type_id | name, category, amount } ], note, occurred_at }
    class InvestmentsController < HouseholdController
      STATUSES = %w[active archived all].freeze
      AMOUNTS = { price: :price_cents, monthly_payment: :monthly_payment_cents, paid_before: :paid_before_cents }.freeze

      before_action :set_investment, except: %i[index create]

      def index
        status = params[:status].presence || "active"
        raise Api::BadRequest, "status must be one of #{STATUSES.join(", ")}." unless STATUSES.include?(status)
        investments = household.investments.ordered
        investments = investments.where(status: status) unless status == "all"
        render_data(investments.map { serializer.investment(it) }, meta: { count: investments.size })
      end

      def show = render_investment

      def create
        @investment = household.investments.new(investment_attributes(create: true))
        @investment.created_by = Current.user
        @investment.save!
        render_investment(status: :created)
      end

      def update
        @investment.update!(investment_attributes)
        render_investment
      end

      def destroy
        @investment.update!(status: "archived", closed_at: Time.current)
        render_investment
      end

      def reopen
        @investment.update!(status: "active", closed_at: nil)
        render_investment
      end

      # 201 with the entry and the paying envelope, like any write, plus the
      # investment with its new totals.
      def pay
        entry = Investments::Pay.call(investment: @investment, user: Current.user, envelope_id: envelope_id_param(:envelope_id),
          principal_cents: cents_param(:amount) || 0, charges: charge_lines, note: params[:note], occurred_at: occurred_at_param)
        render_write(entry, extra: { investment: fresh_serializer.investment(@investment.reload, detail: true) })
      end

      private
        def set_investment
          @investment = household.investments.find(params[:id])
        end

        def render_investment(status: :ok)
          render_data(fresh_serializer.investment(@investment.reload, detail: true), status: status)
        end

        # Amounts as units ("16618") or *_cents. envelope_id: the envelope
        # payments usually come from (null clears it).
        def investment_attributes(create: false)
          attrs = {}
          attrs[:name] = create ? params.require(:name) : params[:name] if create || params.key?(:name)
          %i[payee note target_on currency_code].each { attrs[it] = params[it] if params.key?(it) }
          AMOUNTS.each do |name, column|
            cents = cents_param(name)
            attrs[column] = cents unless cents.nil?
          end
          attrs[:envelope_id] = envelope_id_param(:envelope_id) if params.key?(:envelope_id)
          attrs
        end

        def charge_lines
          lines = params[:charges]
          return [] if lines.blank?
          raise Api::BadRequest, "charges must be a list." unless lines.is_a?(Array)
          lines.map do |line|
            raise Api::BadRequest, "Each charge needs charge_type_id or name, and amount." unless line.respond_to?(:key?)
            { charge_type_id: line[:charge_type_id], name: line[:name], category: line[:category],
              amount_cents: require_cents!(:amount, line) }
          end
        end
    end
  end
end
