module Api
  module V1
    # Base for everything under /api/v1/households/:household_id. Mirrors the
    # web tenancy rule (HouseholdScoped): the household must be one of the
    # token user's memberships, and records load only through it. Anything
    # else is a 404.
    class HouseholdController < BaseController
      before_action :set_household

      private
        def set_household
          membership = Current.user.memberships.includes(:household).find_by!(household_id: params[:household_id])
          Current.membership = membership
          Current.household = membership.household
        end

        def household = Current.household
        def membership = Current.membership

        def serializer
          @serializer ||= Api::Serializer.new(household)
        end

        # Fresh numbers after a write (the memoised snapshot predates it).
        def fresh_serializer
          @serializer = Api::Serializer.new(household)
        end

        def require_owner!
          return if membership.owner?
          render_error(:forbidden, "owner_only", "Only the household owner can do that.")
        end

        def entry_scope
          household.entries.includes(:created_by, :attributed_to, :postings, :spend, :exchange, { reversed_entry: [ :postings, :spend, :exchange, { cash_in: :funding_source } ] },
            { cash_in: :funding_source }, { investment_payment: [ :investment, { charges: :charge_type } ] }, receipts_attachments: :blob)
        end

        # The written entry plus the envelopes it touched, with fresh balances.
        def render_write(entry, status: :created, extra: {})
          s = fresh_serializer
          entry = entry_scope.find(entry.id)
          ids = entry.envelope_postings.map(&:envelope_id)
          ids << entry.spend.budget_envelope_id if entry.spend
          envelopes = s.snapshot.envelopes.select { |e| ids.include?(e.id) }
          render_data({ entry: s.entry(entry), envelopes: envelopes.map { |e| s.envelope(e) } }.merge(extra), status: status)
        end

        # A member of this household by user id, or "me"/"mine" for the token's
        # user. "all", "everyone" or blank is nil. Anyone else is a 404.
        def member_id_param(value)
          value = value.to_s
          return nil if value.blank? || %w[all everyone].include?(value)
          return Current.user.id if %w[me mine].include?(value)
          household.memberships.find_by!(user_id: Integer(value, exception: false) || -1).user_id
        end

        # Envelope by id, scoped to the household (404 otherwise).
        def envelope_id_param(key)
          id = params[key].presence or return nil
          household.envelopes.find(id).id
        end
    end
  end
end
