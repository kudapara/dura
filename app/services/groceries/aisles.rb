module Groceries
  # Aisles for grouping a list, and the small local keyword map that suggests
  # one from an item's name. No AI call: a word in the name picks the aisle,
  # the person can always change it. The same map is handed to the add-item
  # form (as JSON) so the suggestion shows while typing.
  module Aisles
    LABELS = {
      "produce" => "Produce", "dairy" => "Dairy", "meat" => "Meat", "pantry" => "Pantry",
      "household" => "Household", "care" => "Care", "other" => "Other"
    }.freeze
    KEYS = LABELS.keys.freeze

    # Whole words (or their plain plural) only, so "pear" never matches "spear".
    KEYWORDS = {
      "produce" => %w[apple banana orange lemon lime mango pear grape avocado tomato onion potato
                      sweet\ potato cabbage carrot spinach rape covo lettuce cucumber pepper chilli garlic
                      ginger pumpkin butternut beans\ green green\ beans mushroom fruit veg vegetable
                      vegetables herbs coriander peas maize\ cobs mealies okra],
      "dairy" => %w[milk maas amasi yoghurt yogurt cheese butter cream eggs egg margarine sour\ milk],
      "meat" => %w[meat beef chicken pork mince sausage sausages boerewors wors fish kapenta matemba bacon
                   ham lamb goat mutton steak liver offal polony viennas],
      "pantry" => %w[bread rice mealie\ meal mealie-meal roller\ meal sadza flour sugar salt oil cooking\ oil
                     pasta spaghetti macaroni noodles beans tea coffee cereal oats jam peanut\ butter
                     soup soya mince\ soya tinned tin tins baked\ beans sauce tomato\ sauce spice spices
                     curry stock biscuits juice drink drinks cooldrink soda water baking yeast honey],
      "household" => %w[soap dish\ soap washing\ powder detergent bleach jik toilet\ paper tissue tissues
                        candles matches paraffin foil cling\ wrap bin\ bags sponge broom mop
                        batteries bulb globe airtime gas\ refill doom insecticide],
      "care" => %w[toothpaste toothbrush shampoo conditioner lotion vaseline petroleum\ jelly deodorant
                   roll-on pads sanitary nappies diapers wipes razor sunscreen body\ wash bath\ soap
                   medicine panado paracetamol plasters]
    }.freeze

    module_function

    def label(key) = LABELS.fetch(key.to_s, LABELS["other"])

    def valid?(key) = KEYS.include?(key.to_s)

    # The aisle for a name, or "other". Longest keyword wins, so "peanut
    # butter" is Pantry, not Dairy, and "tomato sauce" Pantry, not Produce.
    def suggest(name)
      text = " #{normalize(name)} "
      best = nil
      KEYWORDS.each do |aisle, words|
        words.each do |word|
          next unless text.match?(/ #{Regexp.escape(word)}(s|es)? /)
          best = [ aisle, word.length ] if best.nil? || word.length > best[1]
        end
      end
      best ? best[0] : "other"
    end

    def normalize(name) = name.to_s.downcase.gsub(/[^\p{Alnum}\- ]+/, " ").squish
  end
end
