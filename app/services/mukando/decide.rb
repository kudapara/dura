module Mukando
  # R22 / R24 / M4: a member answers an entry that involves her. Confirming
  # moves the money into confirmed balances once everyone involved has; a
  # dispute flags the entry to the keeper, who corrects it by reversing and
  # re-recording. A member who disputed can still confirm later (the matter
  # was cleared up); a confirmation is final (the keeper reverses instead).
  # People only: the API/CLI never confirms or disputes for an agent (M15).
  class Decide < Base
    attr_reader :group, :user

    def self.confirm(**) = call(state: "confirmed", **)
    def self.dispute(**) = call(state: "disputed", **)

    def initialize(entry:, user:, state:, note: nil)
      @entry, @user, @state, @note = entry, user, state.to_s, note
      @group = entry.group
    end

    private
      def perform
        raise ArgumentError, "state must be confirmed or disputed" unless %w[confirmed disputed].include?(@state)
        @entry.lock!
        raise Error, "This entry was reversed." if @entry.reversed?
        confirmation = @entry.confirmations.find_by(member: actor) or raise Error, "This entry doesn't ask you to confirm it."
        raise Error, "You already confirmed this." if confirmation.confirmed?
        raise Error, "Say what's wrong, so the keeper can put it right." if @state == "disputed" && @note.blank?
        confirmation.update!(state: @state, note: @note, decided_at: Time.current)
        @entry.refresh_status!
        tell(:mukando_disputed, @entry) if @state == "disputed"
        @entry
      end
  end
end
