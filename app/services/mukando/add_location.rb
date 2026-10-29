module Mukando
  # K3 / R28 / M10 / D-4: the keeper names a place money sits: cash with a
  # member, or a member's own account, by label only.
  class AddLocation < Base
    attr_reader :group, :user

    def initialize(group:, user:, holder_member_id:, kind:, label:)
      @group, @user = group, user
      @holder_member_id, @kind, @label = holder_member_id, kind.to_s, label
    end

    private
      def perform
        keeper!
        holder = active_member!(@holder_member_id)
        location = group.locations.new(holder_member: holder, kind: @kind, label: @label)
        raise Error, location.errors.full_messages.to_sentence unless location.save
        location
      end
  end
end
