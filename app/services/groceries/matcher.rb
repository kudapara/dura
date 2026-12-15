module Groceries
  # Conservative name matching between a list item ("Bread", "2 kg rice") and
  # a receipt line ("BAKERS INN BREAD 700G"). Used for price estimates from
  # history and for ticking items off when a receipt is confirmed. Every word
  # of the item that carries meaning must appear in the line; a one-letter or
  # unit word never decides a match.
  module Matcher
    STOP_WORDS = %w[a an and the of for x kg g ml l lt pk pack tin tins loaf loaves bag bags box each].to_set.freeze

    module_function

    def words(text)
      Aisles.normalize(text).split(/[\s\-]+/).map { |w| singular(w) }
        .reject { |w| w.length < 3 || w.match?(/\A\d/) || STOP_WORDS.include?(w) }.uniq
    end

    def match?(item_name, line_name)
      wanted = words(item_name)
      return false if wanted.empty?
      have = words(line_name).to_set
      wanted.all? { |w| have.include?(w) }
    end

    # The same thing to buy, whatever the quantity or plural: "2 kg rice" and
    # "Rice", "Onions" and "onion". Stricter than match? (both ways), so
    # "Bread" and "Brown bread" stay two items.
    def same_item?(a, b)
      wa, wb = words(a), words(b)
      return Aisles.normalize(a) == Aisles.normalize(b) if wa.empty? || wb.empty?
      wa.sort == wb.sort
    end

    def singular(word)
      if word.end_with?("ies") && word.length > 4 then "#{word[0..-4]}y"
      elsif word.end_with?("oes") && word.length > 4 then word[0..-3]
      elsif word.end_with?("s") && !word.end_with?("ss") && word.length > 3 then word[0..-2]
      else word
      end
    end
  end
end
