module Bills
  # Who a bill belongs to: the only writer of bills.split and bill_shares.
  # Runs inside the caller's transaction, after the bill row is saved.
  #
  #   split: "everyone"                       every member, equal shares
  #   split: "equal",  user_ids: [..]         those members, equal shares
  #                                           (one id: theirs alone)
  #   split: "custom", shares: { id => cents } shares that add up to the amount
  #
  # Every user id must be a member of the bill's household (another
  # household's person is refused, not silently dropped). A problem is added
  # to bill.errors and raised as ActiveRecord::RecordInvalid, so the form
  # re-renders and the API answers 422, and the transaction rolls back.
  class Responsibility
    def self.call(...) = new(...).call

    # Re-check a custom split against the bill's (possibly new) amount when
    # the amount changes without new shares.
    def self.recheck(bill)
      return unless bill.split == "custom"
      new(bill: bill, split: "custom", shares: bill.shares.to_h { |s| [ s.user_id, s.share_cents.to_i ] }).call
    end

    def initialize(bill:, split:, user_ids: nil, shares: nil)
      @bill = bill
      @split = split.to_s.presence || "everyone"
      @user_ids = Array(user_ids).compact_blank.map(&:to_i).uniq
      @shares = (shares || {}).to_h.transform_keys(&:to_i)
    end

    def call
      fail!("Pick who pays it: everyone, some members, or custom shares.") unless Bill::SPLITS.include?(@split)
      member_ids = @bill.household.memberships.pluck(:user_id)

      rows = case @split
      when "everyone"
        {}
      when "equal"
        fail!("Pick at least one member.") if @user_ids.empty?
        fail!("Only members of this household can share a bill.") unless (@user_ids - member_ids).empty?
        @user_ids.index_with(nil)
      when "custom"
        shares = @shares.reject { |_, cents| cents.nil? }
        fail!("Give at least one member a share.") if shares.empty?
        fail!("Only members of this household can share a bill.") unless (shares.keys - member_ids).empty?
        unless shares.values.all? { |c| c.is_a?(Integer) && c >= 0 }
          fail!("Each share must be an amount of zero or more.")
        end
        total = shares.values.sum
        if total != @bill.amount_cents
          fail!("The shares add up to #{money(total)}, not #{money(@bill.amount_cents)}.")
        end
        shares.reject { |_, cents| cents.zero? }
      end

      @bill.shares.delete_all
      now = Time.current
      if rows.any?
        BillShare.insert_all(rows.map do |user_id, cents|
          { household_id: @bill.household_id, bill_id: @bill.id, user_id: user_id, share_cents: cents, created_at: now, updated_at: now }
        end)
      end
      @bill.update!(split: @split) if @bill.split != @split
      @bill.shares.reset
      @bill
    end

    private
      def money(cents) = @bill.household.format_money(cents)

      def fail!(message)
        @bill.errors.add(:base, message)
        raise ActiveRecord::RecordInvalid, @bill
      end
  end
end
