module Api
  module V1
    # Where cash comes from (Payoneer, FNB, ...). Cash-ins need one.
    class FundingSourcesController < HouseholdController
      def index
        scope = params[:include_archived].to_s == "true" ? household.funding_sources.order(:archived_at, :id) : household.funding_sources.active
        render_data(scope.map { |f| serializer.funding_source(f) })
      end

      def create
        source = household.funding_sources.create!(name: params.require(:name), currency_code: params[:currency_code].presence&.upcase)
        render_data(serializer.funding_source(source), status: :created)
      end

      def update
        source = household.funding_sources.find(params[:id])
        attrs = {}
        attrs[:name] = params[:name] if params[:name].present?
        attrs[:archived_at] = nil if params[:archived].to_s == "false"
        source.update!(attrs)
        render_data(serializer.funding_source(source))
      end

      def destroy
        source = household.funding_sources.find(params[:id])
        source.update!(archived_at: Time.current)
        render_data(serializer.funding_source(source))
      end
    end
  end
end
