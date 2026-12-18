module Api
  module V1
    # The household's list of extra costs (bank charge, platform fee, VAT).
    #
    #   GET    charge_types?all=1     active ones; all=1 includes archived
    #   POST   charge_types           { name, category: fee|tax|interest|other }
    #   PATCH  charge_types/:id       { name, category, archived: false }
    #   DELETE charge_types/:id       archive (payments that used it keep it)
    class ChargeTypesController < HouseholdController
      before_action :set_charge_type, only: %i[update destroy]

      def index
        types = ChargeType.for(household)
        types = types.active unless params[:all].present?
        render_data(types.map { serializer.charge_type(it) }, meta: { count: types.size })
      end

      def create
        type = household.charge_types.create!(name: params.require(:name), category: params[:category].presence || "fee")
        render_data(serializer.charge_type(type), status: :created)
      end

      def update
        attrs = params.permit(:name, :category).to_h
        attrs[:archived_at] = nil if params.key?(:archived) && !ActiveModel::Type::Boolean.new.cast(params[:archived])
        @charge_type.update!(attrs)
        render_data(serializer.charge_type(@charge_type))
      end

      def destroy
        @charge_type.update!(archived_at: Time.current)
        render_data(serializer.charge_type(@charge_type))
      end

      private
        def set_charge_type
          @charge_type = household.charge_types.find(params[:id])
        end
    end
  end
end
