module Api
  module V1
    # Derived IOUs: which envelope owes which, after borrowing cash.
    class IousController < HouseholdController
      def index
        render_data(serializer.ious)
      end
    end
  end
end
