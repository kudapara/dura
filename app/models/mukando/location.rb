module Mukando
  # Where money physically sits (K3, R28): cash held by a member, or a
  # member's own account, named by a label such as "Tsitsi — EcoCash".
  #
  # D-4 / M10 / C-8 (rulings 5.8): a label, never an account, card or
  # phone number, never an email address. One trailing last-four token
  # (" …1234" or "...1234") is allowed; in the rest, more than 4 digits in
  # total is refused, which catches spaced numbers like "0772 123 456".
  class Location < ApplicationRecord
    KINDS = %w[cash account].freeze
    LABEL_LIMIT = 40
    LAST_FOUR = /\s?(…|\.\.\.)\d{4}\z/
    MAX_DIGITS = 4
    LABEL_ERROR = "Use a short label, like 'Rudo — EcoCash' or 'Chipo — CBZ …1234'. " \
      "Don't enter full account, card or phone numbers.".freeze

    belongs_to :group, class_name: "Mukando::Group", inverse_of: :locations
    belongs_to :holder_member, class_name: "Mukando::Member"

    normalizes :label, with: ->(l) { l.to_s.squish }

    validates :kind, inclusion: { in: KINDS }
    validates :label, presence: true, length: { maximum: LABEL_LIMIT }
    validate :label_is_not_a_number

    scope :usable, -> { where(archived_at: nil) }

    def cash? = kind == "cash"
    def name = "#{label} (#{cash? ? "cash" : "account"}, held by #{holder_member.display_name})"

    def self.number_like?(text)
      rest = text.to_s.sub(LAST_FOUR, "")
      rest.count("0-9") > MAX_DIGITS || rest.include?("@")
    end

    private
      def label_is_not_a_number
        return unless self.class.number_like?(label)
        errors.add(:base, LABEL_ERROR)
      end
  end
end
