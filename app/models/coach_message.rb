class CoachMessage < ApplicationRecord
  belongs_to :household
  belongs_to :user
  belongs_to :receipt_scan, optional: true

  validates :role, inclusion: { in: %w[user assistant] }

  scope :chronological, -> { order(:created_at, :id) }

  def self.history_for(household, user, limit: Rails.configuration.x.coach.history_size)
    where(household: household, user: user, status: "done").order(created_at: :desc, id: :desc).limit(limit).to_a.reverse
  end
end
