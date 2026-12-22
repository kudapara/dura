# One line in a person's inbox: something another member did, or a date that
# came round. Push and the in-app toast are ways of delivering this row.
#
# The row stores ids and counts, never words. What it says is written by its
# kind (Notifications::Kind) from the live records each time it is shown, so
# nothing typed by anyone is copied here and an undone spend stops being
# mentioned.
class Notification < ApplicationRecord
  RETENTION = 90.days

  belongs_to :user
  belongs_to :household, optional: true
  belongs_to :actor, class_name: "User", optional: true
  belongs_to :subject, polymorphic: true, optional: true

  scope :newest_first, -> { order(bumped_at: :desc, id: :desc) }
  scope :unread, -> { where(read_at: nil) }
  # Rows whose kind this release still knows. A kind that was retired leaves
  # rows behind until they are pruned; nothing shows or pushes them.
  scope :known, -> { where(kind: Notifications.kinds.keys) }

  def kind_class = Notifications.kind(kind)
  def presenter = @presenter ||= kind_class.new(self)

  delegate :text, :detail, :path, :icon, :place, :zone, to: :presenter
  delegate :category, to: :kind_class, allow_nil: true

  # Shown at all: its kind still exists and its records are still there.
  def visible? = kind_class.present? && presenter.visible?
  def unread? = read_at.nil?
  def needs_you? = visible? && kind_class.actionable && !presenter.resolved?
  def still_true? = visible? && presenter.still_true?
  def resolved? = !visible? || presenter.resolved?

  # The person saw it in the app after the last thing that joined it.
  def seen? = seen_at.present? && seen_at >= bumped_at

  def self.prune(now: Time.current) = where(created_at: ...(now - RETENTION)).delete_all
end
