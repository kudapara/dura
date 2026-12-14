class CoachMessage < ApplicationRecord
  belongs_to :household
  belongs_to :user
  belongs_to :receipt_scan, optional: true
  # A card of drafted changes (PRD §8.7); only an assistant reply has one.
  has_one :proposal, class_name: "CoachProposal", dependent: :delete

  validates :role, inclusion: { in: %w[user assistant] }

  scope :chronological, -> { order(:created_at, :id) }

  # What the model is told this message said: the text, plus what became of
  # a drafted card, so "did that go through?" gets a true answer.
  def history_content
    proposal ? [ content, proposal.history_note ].compact_blank.join("\n") : content
  end

  def self.history_for(household, user, limit: Rails.configuration.x.coach.history_size)
    where(household: household, user: user, status: "done").includes(:proposal).order(created_at: :desc, id: :desc).limit(limit).to_a.reverse
  end
end
