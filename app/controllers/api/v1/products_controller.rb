module Api
  module V1
    # What the household buys, item by item (docs/api.md, "What we buy"). The
    # same Catalogue::Stats as the web pages: every figure comes from the
    # household's own purchase lines. Nothing here moves money; the writes
    # only tidy the catalogue.
    #
    #   GET   products?period=month|quarter|year|all&sort=spend|often|name   (default quarter, spend)
    #   GET   products/due        what is due before the month ends, the cost, and bill suggestions
    #   GET   products/cuts       nice-to-haves and savings, each per month
    #   GET   products/:id        one item with its shops and purchases
    #   PATCH products/:id        { necessity: need|nice|null, name, aisle }
    #   POST  products/:id/merge  { into_id }
    class ProductsController < HouseholdController
      PERIODS = { "month" => 30, "quarter" => 90, "year" => 365, "all" => nil }.freeze
      SORTS = %w[spend often name].freeze

      before_action :set_product, only: %i[show update merge]

      def index
        period = params[:period].presence || "quarter"
        sort = params[:sort].presence || "spend"
        raise Api::BadRequest, "period must be one of #{PERIODS.keys.join(", ")}." unless PERIODS.key?(period)
        raise Api::BadRequest, "sort must be one of #{SORTS.join(", ")}." unless SORTS.include?(sort)
        range = PERIODS[period] && ((stats.today - PERIODS[period] + 1)..stats.today)
        rows = stats.products.select { it.times_in(range).positive? }
        rows = case sort
        when "often" then rows.sort_by { [ -it.times_in(range), it.product.name ] }
        when "name" then rows.sort_by { it.product.name.downcase }
        else rows.sort_by { [ -it.total_cents(range), it.product.name ] }
        end
        render_data(rows.map { serializer.product(it, range: range) },
          meta: { count: rows.size, period: period, itemised: (serializer.coverage(stats.coverage(range)) if range) }.compact)
      end

      def show
        rows = stats.for(@product)
        render_data(serializer.product_detail(@product, rows))
      end

      def due
        by = household.month_range.end.to_date
        items = stats.due(by: by)
        home = items.select { it.stats.currency_code == household.currency_code }
        render_data({
          by: by.iso8601,
          items: items.map { serializer.product(it.stats).merge(serializer.amount(:estimate, it.estimate_cents, it.stats.currency_code)) },
          **serializer.amount(:total, home.sum(&:estimate_cents)),
          bill_suggestions: Catalogue::BillSuggestions.call(household, stats: stats).map do |s|
            { product_id: s.stats.product.id, name: s.stats.product.name, repeat: s.repeat, times: s.stats.times,
              next_on: s.next_on&.iso8601, **serializer.amount(:amount, s.amount_cents, s.stats.currency_code) }
          end
        })
      end

      def cuts
        range = (stats.today - 89)..stats.today
        saving = ->(row, s, extra) { serializer.product(row).merge(serializer.amount(:saving_monthly, s.monthly_cents, row.currency_code)).merge(extra) }
        render_data({
          itemised: serializer.coverage(stats.coverage(range)),
          nice_to_haves: stats.nice_to_haves.map { serializer.product(it) },
          cheaper_shops: stats.savings("shop").map { |row, s| saving.(row, s, usual_shop: s.detail[:usual].merchant, cheapest_shop: s.detail[:cheapest].merchant) },
          bigger_packs: stats.savings("pack").map { |row, s| saving.(row, s, usual_size: s.detail[:usual], bigger_size: s.detail[:bigger]) },
          price_rises: stats.savings("rise").map { |row, s| saving.(row, s, change: s.detail[:change]) }
        })
      end

      def update
        attrs = params.permit(:name, :necessity, :aisle).to_h
        attrs["necessity"] = attrs["necessity"].presence if attrs.key?("necessity")
        @product.update!(attrs)
        show
      end

      def merge
        into = household.products.find(params.require(:into_id))
        Catalogue::Merge.call(from: @product, into: into)
        @product = into
        show
      rescue Catalogue::Error => e
        render_error(:unprocessable_entity, "cannot_merge", e.message)
      end

      private
        def stats = @stats ||= Catalogue::Stats.new(household)

        def set_product
          @product = household.products.find(params[:id])
        end
    end
  end
end
