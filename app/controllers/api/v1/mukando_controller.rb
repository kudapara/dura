module Api
  module V1
    # Base for /api/v1/mukando (savings groups, tmp/BRIEF.md M15). A group
    # keeps its own book (M1): nothing here loads a household, so a person who
    # is only in a savings group can use the API too.
    #
    # Tenancy is the web's: a group loads only through the token user's own
    # ACTIVE member row, and anything else is a 404. Every write goes through
    # the same Mukando::* services the web uses, so the keeper-only rules,
    # confirmations, custody checks and Legal's conditions are identical on
    # every surface. Every write takes an Idempotency-Key (Api::Idempotent).
    #
    # People only (M15): confirming, disputing, answering a swap or a keeper
    # offer and finalising a share-out are a person's own decisions. The
    # endpoints exist for people using the CLI or their own app; the agent
    # instructions (/developers/agent.md) forbid agents to call them on their
    # own initiative.
    class MukandoController < BaseController
      rescue_from ::Mukando::Error, with: ->(e) { render_error(:unprocessable_entity, "mukando_error", e.message) }

      private
        attr_reader :group, :me

        def my_groups
          ::Mukando::Group.where(id: ::Mukando::Member.active.where(user_id: Current.user.id).select(:group_id))
        end

        def set_group
          @group = my_groups.find(params[:group_id] || params[:id])
          @me = @group.member_for(Current.user)
        end

        def serializer = @serializer ||= Api::MukandoSerializer.new(group, me)
        def keeper? = group.keeper_member_id == me.id

        def require_keeper!
          return if keeper?
          render_error(:forbidden, "keeper_only", "Only the keeper of #{group.name} can do that.")
        end

        # T-2 on every answer: Dura keeps the records; the money stays with the members.
        def render_data(data, status: :ok, meta: nil)
          super(data, status: status, meta: { records_only: ::Mukando::RECORDS_ONLY }.merge(meta || {}))
        end

        # Months are counted from 1 in the API (month 1 = the cycle's first).
        def month_index_param(key = :month, required: false)
          raw = required ? params.require(key) : params[key]
          return nil if raw.blank?
          raise Api::BadRequest, "#{key} must be a month number like 1." unless raw.to_s.match?(/\A\d{1,2}\z/) && raw.to_i.positive?
          raw.to_i - 1
        end

        def date_param(key)
          raw = params[key].presence or return nil
          Date.iso8601(raw.to_s)
        rescue Date::Error
          raise Api::BadRequest, "#{key} must be a date like 2026-11-05."
        end

        def id_param(key, required: true)
          raw = required ? params.require(key) : params[key]
          return nil if raw.blank?
          raise Api::BadRequest, "#{key} must be an id." unless raw.to_s.match?(/\A\d+\z/)
          raw.to_i
        end
    end
  end
end
