module Mukando
  # Where money physically sits (K3, R28): cash held by a member, or a
  # member's own account, named by a label such as "Tsitsi — EcoCash".
  #
  # D-4 / M10: a label, never an account, card or wallet number. Any run of
  # DIGIT_RUN or more digits is refused, counting digits split by spaces,
  # dashes, dots or slashes ("0772 123 456"). A last-four form ("CBZ …1234")
  # has four digits and passes.
  class Location < ApplicationRecord
    KINDS = %w[cash account].freeze
    LABEL_LIMIT = 40
    DIGIT_RUN = 5
    NUMBER_LIKE = /\d(?:[\s\-.\/]*\d){#{DIGIT_RUN - 1},}/

    belongs_to :group, class_name: "Mukando::Group", inverse_of: :locations
    belongs_to :holder_member, class_name: "Mukando::Member"

    normalizes :label, with: ->(l) { l.to_s.squish }

    validates :kind, inclusion: { in: KINDS }
    validates :label, presence: true, length: { maximum: LABEL_LIMIT }
    validate :label_is_not_a_number

    scope :usable, -> { where(archived_at: nil) }

    def cash? = kind == "cash"
    def name = "#{label} (#{cash? ? "cash" : "account"}, held by #{holder_member.display_name})"

    def self.number_like?(text) = text.to_s.match?(NUMBER_LIKE)

    private
      def label_is_not_a_number
        return unless self.class.number_like?(label)
        errors.add(:label, "can't hold an account, card or phone number. Use a name like \"Tsitsi — EcoCash\" " \
          "(the last four digits are fine)")
      end
  end
end
