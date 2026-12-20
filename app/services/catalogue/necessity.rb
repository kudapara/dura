module Catalogue
  # Need or nice-to-have. A member's own choice on the product always wins.
  # Without one, the curator's answer (Catalogue::Curator, a model, when the
  # household has AI on) is the suggestion. A product the curator has not
  # looked at (AI off, or not yet) gets a guess from the name and the aisle,
  # with no AI call. No suggestion is made where there is no clue.
  module Necessity
    LABELS = { "need" => "Need", "nice" => "Nice-to-have" }.freeze
    NICE = %w[sweet chocolate candy chip crisp snack biscuit cookie cake doughnut donut pie pastry
              soda cooldrink coke fanta sprite pepsi juice energy\ drink beer wine cider spirit whisky
              vodka gin brandy liquor alcohol cigarette tobacco pizza burger takeaway take-away
              ice\ cream popcorn chewing\ gum lotto lottery].freeze
    NEED_AISLES = %w[produce dairy meat household care].freeze
    NEED = %w[bread rice mealie\ meal roller\ meal flour sugar salt oil pasta bean tea soya yeast water
              electricity token zesa gas paraffin airtime data fuel petrol diesel rent school\ fees
              medicine transport kombi fare].freeze

    module_function

    # [necessity, suggested?]: ["nice", true] is Dura's guess, ["need", false] a member's choice.
    def for(product)
      return [ product.necessity, false ] if product.necessity
      return [ product.suggested_necessity, true ] if product.curated_at
      [ suggest(product.name, product.aisle), true ]
    end

    def suggest(name, aisle = nil)
      text = " #{Groceries::Aisles.normalize(name)} "
      return "nice" if matches?(text, NICE)
      return "need" if matches?(text, NEED) || NEED_AISLES.include?(aisle)
      nil
    end

    def matches?(text, words) = words.any? { |w| text.match?(/ #{Regexp.escape(w)}(s|es)? /) }
  end
end
