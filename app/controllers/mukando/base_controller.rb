# Mukando on the web (tmp/BRIEF.md M9, M13, M14). A group keeps its own book
# (M1): these screens never load a household, so a person who only belongs
# to a savings group (no table of her own) can use them.
#
# Tenancy: a group is loaded only through the signed-in person's own active
# membership; anyone else gets a 404, the same as a missing group. Every rule
# lives in the Mukando::* services; controllers read params and say what
# happened. A refusal (Mukando::Error) comes back as the message people see.
module Mukando
  class BaseController < ApplicationController
    skip_household
    before_action -> { @sheet_host = true }
    helper_method :group, :me, :gmoney

    rescue_from Mukando::Error, with: :mukando_error

    private
      attr_reader :group, :me

      def my_groups
        Mukando::Group.where(id: Mukando::Member.active.where(user_id: Current.user.id).select(:group_id))
      end

      def set_group
        @group = my_groups.find(params[:group_id] || params[:id])
        @me = @group.member_for(Current.user)
      end

      def require_keeper!
        raise ActiveRecord::RecordNotFound unless group.keeper_member_id == me.id
      end

      def gmoney(cents) = group.format_money(cents)

      # Amounts typed by people are currency units ("100", "12.50").
      def cents_param(value)
        return nil if value.blank?
        cents = Money.parse(value.to_s)
        cents.is_a?(Integer) ? cents : raise(Mukando::Error, "Enter an amount like 100 or 12.50.")
      end

      # Back to the page the form was on, with the refusal on top.
      def mukando_error(error)
        redirect_back_or_to (group ? mukando_group_path(group) : mukando_root_path), alert: error.message, status: :see_other
      end
  end
end
