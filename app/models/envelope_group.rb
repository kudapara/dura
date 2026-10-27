# A named section of the household's table (Bills, Kids, Fun), BRIEF R5-R8.
# Groups belong to the household, so everyone sees the same grouping; how the
# table shows them (the Groups style) is each person's own setting.
#
# An envelope is in at most one group (envelopes.envelope_group_id). Deleting a
# group only ungroups its envelopes: they are never archived or deleted. The
# piggy bank is never in a group. Group order and membership are rewritten in
# one go by Envelopes::Arrange; this model covers create, rename and delete.
class EnvelopeGroup < ApplicationRecord
  NAME_LENGTH = 30

  belongs_to :household
  # Ungroup, don't destroy. The FK does the same (ON DELETE SET NULL); doing it
  # here first keeps it explicit and covers every envelope, archived ones too.
  has_many :envelopes, dependent: :nullify

  normalizes :name, with: ->(n) { n.to_s.squish }

  validates :name, presence: true, length: { maximum: NAME_LENGTH },
    uniqueness: { scope: :household_id, case_sensitive: false, message: "is already a group" }

  scope :ordered, -> { order(:position, :id) }

  before_create :assign_position
  after_commit -> { household.broadcast_table_refresh }

  private
    def assign_position
      self.position = (household.envelope_groups.maximum(:position) || 0) + 1 if position.to_i.zero?
    end
end
