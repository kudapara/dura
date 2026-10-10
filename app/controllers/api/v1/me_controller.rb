module Api
  module V1
    class MeController < BaseController
      def show
        render_data(Api::Serializer.new.me(Current.user))
      end
    end
  end
end
