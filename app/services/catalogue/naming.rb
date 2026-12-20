module Catalogue
  # Turns a recorded line ("Cooking oil 2L x2") into the product it is
  # ("Cooking oil"), its pack size ("2L") and how many were bought (2), with
  # no AI call. Used for lines the reader did not describe: receipts confirmed
  # before the catalogue existed, and lines typed in by hand.
  module Naming
    Parsed = Data.define(:product, :size, :quantity)

    SIZE = /(?<![\p{Alnum}.,])(\d+(?:[.,]\d+)?)\s?(kg|g|ml|l|lt|ltr|litres?|liters?)(?![\p{Alnum}])/i
    TIMES = /(?<![\p{Alnum}])(?:x\s?(\d{1,3})|(\d{1,3})\s?x)(?![\p{Alnum}])/i
    # Lines that are part of the bill but are not things bought.
    NOT_GOODS = /\b(vat|tax|levy|imtt|service charge|delivery|deposit|tip|gratuity|rounding|discount|coupon|change)\b/i

    module_function

    # nil when the line is not something bought (tax, delivery, a deposit).
    def parse(line)
      text = line.to_s.squish
      return nil if text.blank? || text.match?(NOT_GOODS)
      size = text[SIZE]&.delete(" ")
      times = text.match(TIMES)
      quantity = times && (times[1] || times[2]).to_i
      product = text.gsub(SIZE, " ").gsub(TIMES, " ").gsub(/[\s,;:\-]+\z/, "").squish
      product = text if key(product).blank?
      Parsed.new(product: display(product), size: size, quantity: quantity&.positive? ? quantity : nil)
    end

    # What makes two names the same product in one household: the meaningful
    # words, in any order ("2 kg rice" and "Rice"; "Onions" and "onion").
    def key(name)
      words = Groceries::Matcher.words(name)
      (words.any? ? words.sort.join(" ") : Groceries::Aisles.normalize(name)).first(120)
    end

    # "BAKERS INN BREAD" is shouted on the slip; the catalogue says "Bakers inn bread".
    def display(name)
      text = name.to_s.squish.first(Product::NAME_LENGTH)
      text = text.downcase if text == text.upcase
      text.sub(/\A\p{Ll}/) { it.upcase }
    end
  end
end
