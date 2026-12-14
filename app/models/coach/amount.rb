module Coach
  # A money value in a tool result. The model sees a plain number (12.5), as
  # before; the server keeps the integer cents, so a UI block can show the
  # exact amount the tool computed (Coach::Ui never trusts a number the model
  # typed). Compares and does arithmetic like the Float it stands for.
  class Amount < SimpleDelegator
    attr_reader :cents

    def initialize(cents)
      @cents = cents.to_i
      super((@cents / 100.0).round(2))
    end

    def as_json(*) = __getobj__
    def to_json(*args) = __getobj__.to_json(*args)
    def inspect = __getobj__.inspect
  end
end
