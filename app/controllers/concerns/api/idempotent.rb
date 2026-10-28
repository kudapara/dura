module Api
  # Safe retries for writes. A client sends `Idempotency-Key: <anything unique>`
  # with a POST/PATCH/PUT/DELETE; the first successful (or 4xx) answer is
  # stored for 24 hours and replayed for the same key, with
  # `Idempotent-Replayed: true`. The same key with a different request is a
  # 422; a key whose first request is still running is a 409.
  #
  # Exceptions bubble through here before rescue_from renders them, so failed
  # writes (ledger errors, 404s raised as exceptions, 500s) release the key and
  # can be retried; nothing was written for them.
  module Idempotent
    extend ActiveSupport::Concern

    HEADER = "Idempotency-Key".freeze
    WRITE_METHODS = %w[POST PATCH PUT DELETE].freeze

    private
      def idempotently
        key = request.headers[HEADER].to_s.strip
        return yield if key.empty? || !WRITE_METHODS.include?(request.method) || Current.user.nil?
        if key.length > 255
          return render json: { error: { code: "bad_request", message: "#{HEADER} must be at most 255 characters." } }, status: :bad_request
        end

        record = claim_idempotency_key(key) or return
        begin
          yield
        rescue Exception # rubocop:disable Lint/RescueException -- release the key, then re-raise untouched
          record.destroy
          raise
        end

        if response.status >= 500
          record.destroy
        else
          body = JSON.parse(response.body.presence || "null") rescue nil
          # Encrypted at rest (IdempotencyKey); tied to the household (set by
          # the household before_action during the yield) so it is deleted with it.
          record.update!(response_status: response.status, response_body: body, household: Current.household)
        end
      end

      # Returns the new key row, or renders the replay/conflict and returns nil.
      def claim_idempotency_key(key)
        fingerprint = idempotency_fingerprint
        IdempotencyKey.expired.where(user: Current.user, key: key).delete_all
        IdempotencyKey.create!(user: Current.user, key: key, fingerprint: fingerprint)
      rescue ActiveRecord::RecordNotUnique
        existing = IdempotencyKey.find_by!(user: Current.user, key: key)
        if existing.fingerprint != fingerprint
          render json: { error: { code: "idempotency_key_reused",
            message: "That #{HEADER} was already used for a different request." } }, status: :unprocessable_entity
        elsif !existing.finished?
          render json: { error: { code: "idempotency_key_in_progress",
            message: "A request with that #{HEADER} is still running. Retry in a moment." } }, status: :conflict
        else
          response.headers["Idempotent-Replayed"] = "true"
          render json: existing.replay_body, status: existing.response_status
        end
        nil
      end

      def idempotency_fingerprint
        payload = request.query_parameters.merge(request.request_parameters).deep_transform_values do |v|
          v.respond_to?(:original_filename) ? [ v.original_filename, v.size ] : v
        end
        Digest::SHA256.hexdigest([ request.method, request.path, payload.sort.to_json ].join("\n"))
      end
  end
end
