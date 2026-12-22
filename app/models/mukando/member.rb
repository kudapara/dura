module Mukando
  # A person in a group (R19). She joined herself, with the group consent
  # (M9, D-3): nothing in the book can name a member row before it exists.
  #
  # C-6: withdrawing consent is possible at any time (Mukando::Withdraw);
  # leaving waits for the cycle to close (Mukando::Leave).
  #
  # Members see each other's first names only, never emails (M11). After she
  # leaves (or closes her account) the row is pseudonymised: user_id goes and
  # her name becomes "Former member 3" everywhere in the book (M12, D-6).
  class Member < ApplicationRecord
    belongs_to :group, class_name: "Mukando::Group", inverse_of: :members
    belongs_to :user, optional: true

    # What this group may send to her phone (Settings > Notifications).
    include NotificationLevel

    validates :position, numericality: { only_integer: true, greater_than: 0 }
    validates :consent_version, :consented_at, :joined_at, presence: true
    # C-5 / rulings 5.3A: a joiner's id or the starter's id, nothing else.
    validates :consent_version, inclusion: { in: Mukando::GROUP_CONSENT_VERSIONS }

    # Joined, not left, not withdrawn, not pseudonymised: may act, may be
    # recorded for, is in the next cycle.
    scope :active, -> { where(left_at: nil, pseudonymised_at: nil, withdrawn_at: nil).where.not(user_id: nil) }

    def active? = left_at.nil? && pseudonymised_at.nil? && withdrawn_at.nil? && user_id.present?
    # C-6: she withdrew her group consent (or is closing her account). Only
    # entries that settle her current cycle may still name her.
    def withdrawn? = withdrawn_at.present?
    def settling_only? = withdrawn? && left_at.nil?
    def pseudonymised? = pseudonymised_at.present?
    def keeper? = group.keeper_member_id == id

    def display_name
      pseudonym.presence || user&.display_name || "Former member #{position}"
    end

    # D-6: the name goes, the records stay (other members' claims and the
    # share-out still need them).
    # C-5: her copy of what she agreed to.
    def consent_copy = Mukando.consent_text(group_name: group.name, keeper_name: group.keeper&.display_name.to_s, version: consent_version)

    # leave: false keeps her in a running cycle (closure mid-cycle, C-6) so
    # the keeper can still record what settles it.
    #
    # C-12 (h): place labels are free text and often carry the holder's
    # first name ("Rudo — EcoCash"), so her name goes from the labels of the
    # places she held too ("Former member 3 — EcoCash"). Written with
    # update_columns: the pseudonym's digits must not trip the 5.8 rule.
    def pseudonymise!(now: Time.current, leave: true)
      transaction do
        scrub_place_labels!(user&.display_name, "Former member #{position}")
        update!(user_id: nil, pseudonym: "Former member #{position}", pseudonymised_at: now,
          left_at: leave ? (left_at || now) : left_at)
      end
    end

    private
      def scrub_place_labels!(name, pseudonym)
        return if name.blank?
        word = /(?<![[:alnum:]])#{Regexp.escape(name)}(?![[:alnum:]])/i
        Mukando::Location.where(holder_member_id: id).find_each do |place|
          scrubbed = place.label.gsub(word, pseudonym)
          place.update_columns(label: scrubbed, updated_at: Time.current) if scrubbed != place.label
        end
      end
  end
end
