module Api
  module V1
    # JSON API for apps, scripts and AI agents (docs/api.md).
    #
    # Auth: `Authorization: Bearer dura_...`. Tokens are sessions (Session.issue_token!).
    # Envelope: `{ data, meta }` on success, `{ error: { code, message, details } }`
    # on failure. Household-scoped controllers 404 on any household or record the
    # token's user cannot see, never 403, so ids can't be probed.
    #
    # Every write goes through the same Ledger services the web app uses, so
    # balances, IOUs, live updates on partners' screens and stamps behave the
    # same whichever surface recorded the change.
    class BaseController < ActionController::API
      include Api::Idempotent

      before_action :authenticate!
      # K-4: no household records over the API until the person has given the
      # current core consent, which they do in a browser (/consent).
      before_action :require_core_consent!
      around_action :idempotently
      skip_before_action :authenticate!, :require_core_consent!, only: :route_not_found

      rescue_from ActiveRecord::RecordNotFound, with: -> { render_error(:not_found, "not_found", "Not found.") }
      rescue_from ActionController::ParameterMissing do |e|
        render_error(:bad_request, "parameter_missing", "Missing parameter: #{e.param}.")
      end
      rescue_from ActiveRecord::RecordInvalid do |e|
        render_error(:unprocessable_entity, "invalid", e.record.errors.full_messages.to_sentence, details: e.record.errors.to_hash(true))
      end
      rescue_from Ledger::Error, with: ->(e) { render_error(:unprocessable_entity, "ledger_error", e.message) }
      rescue_from Api::BadRequest, with: ->(e) { render_error(:bad_request, "bad_request", e.message) }

      def route_not_found
        render_error(:not_found, "route_not_found", "No such endpoint: #{request.method} #{request.path}. See docs/api.md.")
      end

      private
        def authenticate!
          token = request.authorization.to_s[/\ABearer\s+(\S+)\z/i, 1]
          session = Session.find_by_token(token) if token
          return render_error(:unauthorized, "unauthorized", "Missing or invalid API token.") unless session && !session.user.disabled?

          session.touch_last_used!
          Current.session = session
        end

        def require_core_consent!
          return if Current.user.core_consent?
          render_error(:forbidden, "consent_required",
            "Open #{consent_url} in a browser and agree to Dura's terms to keep using the API.")
        end

        def render_data(data, status: :ok, meta: nil)
          body = { data: data }
          body[:meta] = meta if meta
          render json: body, status: status
        end

        def render_error(status, code, message, details: nil)
          error = { code: code, message: message }
          error[:details] = details if details
          render json: { error: error }, status: status
        end

        # --- Parameter helpers -------------------------------------------------

        # Amounts arrive either as `<name>_cents` (integer) or `<name>` in
        # currency units ("12.50", 12.5 or 12 all mean twelve-and-a-bit units,
        # never cents). Returns nil when neither is given.
        def cents_param(name, source = params, minor_units: 2)
          cents = source[:"#{name}_cents"]
          if !cents.nil? && cents != ""
            return cents if cents.is_a?(Integer)
            raise Api::BadRequest, "#{name}_cents must be a whole number of cents." unless cents.to_s.match?(/\A-?\d+\z/)
            return cents.to_i
          end
          units = source[name]
          return nil if units.nil? || units == ""
          Money.parse(units.to_s, minor_units: minor_units) || raise(Api::BadRequest, "#{name} must be an amount like 12.50.")
        end

        def require_cents!(name, source = params, minor_units: 2)
          cents_param(name, source, minor_units: minor_units) || raise(ActionController::ParameterMissing.new(name))
        end

        # ISO 8601 time, or a plain date (noon in the household's time zone).
        # Backdating is allowed (importing history); the future is not.
        def occurred_at_param
          raw = params[:occurred_at].presence or return nil
          zone = Current.household.zone
          time = if raw.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/)
            date = Date.iso8601(raw)
            zone.local(date.year, date.month, date.day, 12)
          else
            Time.iso8601(raw.to_s).in_time_zone(zone)
          end
          raise Api::BadRequest, "occurred_at can't be in the future." if time > 5.minutes.from_now
          time = Time.current if time > Time.current
          time
        rescue ArgumentError, Date::Error
          raise Api::BadRequest, "occurred_at must be ISO 8601, like 2026-10-09 or 2026-10-09T14:30:00+02:00."
        end

        def page_params(max: 100, default: 25)
          page = [ params[:page].to_i, 1 ].max
          per_page = params[:per_page].to_i
          per_page = default unless per_page.positive?
          [ page, [ per_page, max ].min ]
        end
    end
  end
end
