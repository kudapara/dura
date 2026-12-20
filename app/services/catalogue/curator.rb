module Catalogue
  # Keeps a household's catalogue tidy with a model, where rules fall short:
  # which names are the same thing ("Mazoe orange crush" and "Orange crush"),
  # which aisle a thing belongs to, and whether it looks like a need or a
  # nice-to-have. Runs in the background after new products appear, for a
  # household with AI on (AiGate, the household background rule). With AI off
  # nothing is sent and the rules stand (Naming, Aisles, Necessity).
  #
  # Only names leave: the new products' names and the names already in the
  # catalogue. No amounts, dates or people (Privacy Notice, section 5).
  #
  # The model only suggests. A member's own need or nice-to-have is never
  # touched, a merge is the same Catalogue::Merge a member can do, and a
  # member can move any purchase back ("Not this?").
  class Curator
    BATCH = 40
    MAX_BATCHES = 5
    MAX_KNOWN = 300
    NECESSITIES = %w[need nice unsure].freeze

    PROMPT = <<~MD.freeze
      You keep a household's list of the things it buys tidy. The household is
      in Zimbabwe or southern Africa; the names come from till slips, shopping
      lists and what people typed.

      For each NEW item, say:
      - same_as: when it is clearly the same thing as an item on the EXISTING
        list or as an earlier NEW item (a brand, size, spelling or wording of
        the same thing: "Mazoe orange crush" and "Orange crush", "Bakers inn
        bread" and "Bread"), give that item's name exactly as written.
        Otherwise leave it empty. Different things stay apart: brown bread is
        not white bread, and chicken is not beef. When unsure, leave it empty.
      - name: the plain name a person would call it, without brand, size or
        count, with a capital first letter. Keep the given name when it is
        already plain.
      - aisle: where it belongs.
      - necessity: "need" for things a household cannot reasonably go without
        (staple food, cleaning, hygiene, medicine, power, transport, school),
        "nice" for treats and wants (sweets, fizzy drinks, alcohol, takeaways,
        snacks, entertainment), and "unsure" when the name does not tell you.

      Return one entry for every NEW item, with "item" set to its name exactly
      as given.
    MD

    def self.call(household) = new(household).call

    def initialize(household)
      @household = household
    end

    # How many products were looked at.
    def call
      return 0 unless Receipts.configured? && AiGate.allowed?(household: @household, user: nil)
      done = 0
      MAX_BATCHES.times do
        pending = @household.products.where(curated_at: nil).order(:id).limit(BATCH).to_a
        break if pending.empty?
        apply(pending, ask(pending))
        done += pending.size
      end
      done
    rescue RubyLLM::Error, Faraday::Error, Timeout::Error, JSON::ParserError => e
      # A parse error's message quotes the reply, i.e. the household's item names.
      Rails.logger.warn({ event: "catalogue.curate_error", household_id: @household.id, error: e.class.name }.to_json)
      done.to_i
    end

    def schema
      {
        name: "catalogue",
        schema: {
          type: "object", additionalProperties: false,
          properties: {
            items: {
              type: "array",
              items: {
                type: "object", additionalProperties: false,
                properties: {
                  item: { type: "string" }, same_as: { type: "string" }, name: { type: "string" },
                  aisle: { type: "string", enum: Groceries::Aisles::KEYS },
                  necessity: { type: "string", enum: NECESSITIES }
                },
                required: %w[item same_as name aisle necessity]
              }
            }
          },
          required: %w[items]
        }
      }
    end

    private
      # Seam for tests: returns the parsed reply.
      def ask(pending)
        known = @household.products.where.not(curated_at: nil).order(updated_at: :desc).limit(MAX_KNOWN).pluck(:name)
        question = +"NEW items:\n#{pending.map { "- #{it.name}" }.join("\n")}\n"
        question << "\nEXISTING list:\n#{known.map { "- #{it}" }.join("\n")}\n" if known.any?
        response = AiGate.chat(household: @household, user: nil, model: Receipts.model, provider: Receipts.provider, assume_model_exists: true)
          .with_instructions(PROMPT).with_schema(schema).with_temperature(0).ask(question)
        Coach.log_usage(@household, tokens: Coach.tokens_used(response), kind: "catalogue")
        content = response.content
        content.is_a?(Hash) ? content : JSON.parse(content.to_s)
      end

      def apply(pending, data)
        answers = Array(data.to_h.stringify_keys["items"]).map { it.to_h.stringify_keys }.index_by { it["item"].to_s.squish.downcase }
        pending.each do |product|
          answer = answers[product.name.downcase]
          settle(product, answer) if answer
        rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotFound, ActiveRecord::RecordNotUnique, Catalogue::Error => e
          Rails.logger.warn({ event: "catalogue.curate_skip", product_id: product.id, error: e.class.name }.to_json)
        ensure
          # Looked at, whatever came of it: never ask about the same product twice.
          Product.where(id: product.id).update_all(curated_at: Time.current)
        end
      end

      def settle(product, answer)
        target = same_as(product, answer["same_as"]) || same_as(product, answer["name"])
        return Merge.call(from: product, into: target) if target
        name = Naming.display(answer["name"].to_s)
        suggestion = answer["necessity"].presence_in(Product::NECESSITIES)
        product.update!(
          name: name.presence || product.name,
          aisle: answer["aisle"].presence_in(Groceries::Aisles::KEYS) || product.aisle,
          suggested_necessity: suggestion
        )
      end

      # The other product a name points at: by its exact name, or because the
      # plain name the model gave is already another product's key.
      def same_as(product, name)
        name = name.to_s.squish
        return if name.blank?
        others = @household.products.where.not(id: product.id)
        others.find_by("LOWER(name) = ?", name.downcase) || others.find_by(key: Naming.key(name))
      end
  end
end
