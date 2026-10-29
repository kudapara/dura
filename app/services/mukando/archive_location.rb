module Mukando
  # A location that no longer holds anything can be put away (never deleted:
  # past entries still name it).
  class ArchiveLocation < Base
    attr_reader :group, :user

    def initialize(group:, user:, location_id:)
      @group, @user, @location_id = group, user, location_id
    end

    private
      def perform
        keeper!
        location = location!(@location_id)
        book = group.book
        unless book.balance_cents(location).zero? && book.waiting_change_cents(location).zero?
          raise Error, "Hand over what #{location.label} holds first."
        end
        location.update!(archived_at: Time.current)
        location
      end
  end
end
