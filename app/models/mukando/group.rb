module Mukando
  # A savings group (R18): one currency, one keeper, its own book (M1).
  # Members are invite-only and capped at MAX_MEMBERS (R49, L-6).
  class Group < ApplicationRecord
    MIN_MEMBERS = 2
    MAX_MEMBERS = 30
    NAME_LIMIT = 60

    has_many :members, -> { order(:position) }, class_name: "Mukando::Member", inverse_of: :group
    has_many :invites, class_name: "Mukando::Invite", inverse_of: :group
    has_many :cycles, -> { order(:number) }, class_name: "Mukando::Cycle", inverse_of: :group
    has_many :locations, class_name: "Mukando::Location", inverse_of: :group
    has_many :entries, class_name: "Mukando::Entry", inverse_of: :group
    has_many :loans, class_name: "Mukando::Loan", inverse_of: :group
    belongs_to :keeper, class_name: "Mukando::Member", foreign_key: :keeper_member_id, optional: true
    belongs_to :keeper_offer, class_name: "Mukando::Member", foreign_key: :keeper_offer_member_id, optional: true

    normalizes :name, with: ->(n) { n.to_s.strip }
    normalizes :currency_code, with: ->(c) { c.to_s.strip.upcase }

    validates :name, presence: true, length: { maximum: NAME_LIMIT }
    validates :currency_code, length: { is: 3 }
    validates :currency_symbol, presence: true, length: { maximum: 4 }
    validates :contribution_day, numericality: { only_integer: true, in: 1..28 }
    validates :closed_circle_confirmed_at, :closed_circle_version, presence: true
    validate -> { errors.add(:time_zone, "is not a known time zone") unless ActiveSupport::TimeZone[time_zone.to_s] }

    def zone = ActiveSupport::TimeZone[time_zone] || ActiveSupport::TimeZone["UTC"]
    def today = Time.current.in_time_zone(zone).to_date
    def format_money(cents) = Money.format(cents, symbol: currency_symbol)

    def active_members = members.active
    def open_cycle = cycles.open.first
    def latest_cycle = cycles.reorder(number: :desc).first

    # The person's own membership, if she is still in the group.
    def member_for(user) = user && members.active.find_by(user_id: user.id)
    def keeper?(user) = user.present? && keeper&.user_id == user.id

    def full? = active_members.count >= MAX_MEMBERS

    # Disputed entries waiting for the keeper to reverse and re-record (R24).
    def flagged_entries = entries.where(status: "disputed").order(:id)

    def book = Book.new(self)

    # The group and everything in its book, children first (member FKs don't
    # cascade, so nothing can delete a member row by accident).
    def destroy_book!
      transaction do
        mine = ->(model) { model.where(group_id: id) }
        cycle_ids = mine.(Cycle).select(:id)
        Confirmation.where(entry_id: mine.(Entry).select(:id)).delete_all
        mine.(Entry).where.not(reverses_id: nil).delete_all
        mine.(Entry).delete_all
        mine.(Loan).delete_all
        Swap.where(cycle_id: cycle_ids).delete_all
        Turn.where(cycle_id: cycle_ids).delete_all
        mine.(Cycle).delete_all
        mine.(Location).delete_all
        mine.(Invite).delete_all
        update_columns(keeper_member_id: nil, keeper_offer_member_id: nil)
        mine.(Member).delete_all
        self.class.where(id: id).delete_all
      end
    end
  end
end
