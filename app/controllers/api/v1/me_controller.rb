module Api
  module V1
    class MeController < BaseController
      # Who am I works before consent (account details, no household records).
      skip_before_action :require_core_consent!

      def show
        render_data(Api::Serializer.new.me(Current.user))
      end
    end
  end
end
