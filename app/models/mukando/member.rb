module Mukando
  # A person in a group (R19). She joined herself, with the group consent
  # (M9, D-3): nothing in the book can name a member row before it exists.
  #
  # Members see each other's first names only, never emails (M11). After she
  # leaves (or closes her account) the row is pseudonymised: user_id goes and
  # her name becomes "Former member 3" everywhere in the book (M12, D-6).
  class Member < ApplicationRecord
    belongs_to :group, class_name: "Mukando::Group", inverse_of: :members
    belongs_to :user, optional: true

    validates :position, numericality: { only_integer: true, greater_than: 0 }
    validates :consent_version, :consented_at, :joined_at, presence: true

    # Joined, not left, not pseudonymised: may be recorded for, may act.
    scope :active, -> { where(left_at: nil, pseudonymised_at: nil).where.not(user_id: nil) }

    def active? = left_at.nil? && pseudonymised_at.nil? && user_id.present?
    def pseudonymised? = pseudonymised_at.present?
    def keeper? = group.keeper_member_id == id

    def display_name
      pseudonym.presence || user&.display_name || "Former member #{position}"
    end

    # D-6: the name goes, the records stay (other members' claims and the
    # share-out still need them).
    def pseudonymise!(now: Time.current)
      update!(user_id: nil, pseudonym: "Former member #{position}", pseudonymised_at: now, left_at: left_at || now)
    end
  end
end
