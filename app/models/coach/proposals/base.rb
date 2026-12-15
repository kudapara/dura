module Coach
  module Proposals
    # One drafted change. Attributes are typed (ActiveModel::Attributes) and
    # hold ids, never names; every id is checked again against the household
    # when the card is built and again, by the service, when it is confirmed.
    class Base
      include ActiveModel::Model
      include ActiveModel::Attributes

      MAX_CENTS = 1_000_000_000 # $10M: past this it is a typo, not a plan
      NOTE_LIMIT = 500

      class << self
        def key = name.demodulize.underscore
        def tool_name = "propose_#{key}"

        def tool_description(text = nil)
          text ? @tool_description = text : @tool_description
        end

        def tool_params = @tool_params ||= {}

        # Same options as RubyLLM::Tool.parameter (type:, description:, required:).
        def tool_param(name, **options) = tool_params[name] = options

        # The model's arguments (names and plain numbers) -> an instance, or an
        # error String to hand back to the model. Subclasses implement it.
        def from_tool(_args, household:, user:) = raise(NotImplementedError)

        def from_payload(payload, household:, user:)
          new(household: household, user: user, **payload.symbolize_keys.slice(*attribute_names.map(&:to_sym)))
        end
      end

      attr_reader :household, :user

      def initialize(household:, user:, **attributes)
        @household, @user = household, user
        super(**attributes)
      end

      def key = self.class.key
      def to_payload = { "type" => key }.merge(attributes.transform_values { it.is_a?(Date) ? it.iso8601 : it })

      # What the card lists: one plain sentence, plus an optional smaller line
      # (before -> after), or several (an Array). Built from the household's
      # current records.
      def summary = raise(NotImplementedError)
      def detail = nil

      # Optional extra words for the model with the draft (what was left off).
      def tool_note = nil

      # [summary, detail] for the card. A line whose records have gone since
      # (an envelope archived) still renders, without the details.
      def card_text
        [ summary, detail ]
      rescue NoMethodError
        [ "A change that no longer matches the table", nil ]
      end

      # Does the change through the normal service as user. Raises Failed,
      # Ledger::Error or ActiveRecord::RecordInvalid with a message for the
      # card. Returns a Hash stored on the proposal: "text" (what was done) and
      # optionally "entry_id" (undo) or "path" (where to change it later).
      def apply! = raise(NotImplementedError)

      private
        def money(cents) = household.format_money(cents)
        def date(value) = I18n.l(value, format: "%-d %b %Y")
        def envelope_label(envelope) = [ envelope.emoji, envelope.name ].compact_blank.join(" ")

        def envelopes = household.envelopes
        def find_envelope(id, spendable: false) = id && (spendable ? envelopes.spendable : envelopes.active).find_by(id: id)

        def check_envelope(attribute, label, spendable: false)
          errors.add(:base, "#{label} isn't one of this household's #{"spending " if spendable}envelopes.") unless find_envelope(public_send(attribute), spendable: spendable)
        end

        def check_amount(attribute, label = "Amount", allow_zero: false)
          cents = public_send(attribute)
          ok = cents.is_a?(Integer) && (allow_zero ? cents >= 0 : cents.positive?) && cents <= MAX_CENTS
          errors.add(:base, "#{label} must be #{allow_zero ? "zero or more" : "more than zero"}.") unless ok
        end

        class << self
          private
            def cents_from(value) = value.nil? ? nil : Money.parse(value.to_s)

            # YYYY-MM-DD from the model -> [date, error].
            def date_from(value, label = "date")
              return [ nil, nil ] if value.blank?
              [ Date.iso8601(value.to_s), nil ]
            rescue Date::Error
              [ nil, "Use YYYY-MM-DD for the #{label}." ]
            end
        end
    end

    # A stored line whose type no longer exists. It never validates, so a card
    # holding one can't be confirmed.
    class Unknown < Base
      attribute :type, :string
      validate { errors.add(:base, "This card holds a change the coach can no longer make.") }
      def summary = "A change the coach can no longer make"
      def to_payload = { "type" => type }
    end
  end
end
