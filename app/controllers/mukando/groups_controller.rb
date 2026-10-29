# Mukando > my groups, starting a group (R18, M13/T-4, M9) and a group's home
# (M14: this month, my position, waiting for me, pool by location, rules).
#
# Starting a group is two steps so the agreement shows the real group name:
#   1. name, contribution day, currency and the T-4 closed-circle tick;
#   2. the group agreement (Legal 5.3) with its own tick, then create.
module Mukando
  class GroupsController < BaseController
    before_action :set_group, only: :show

    CURRENCIES = [
      [ "US dollar ($)", "USD", "$" ],
      [ "South African rand (R)", "ZAR", "R" ],
      [ "Zimbabwe Gold (ZiG)", "ZWG", "ZiG" ]
    ].freeze

    def index
      @groups = my_groups.includes(:keeper).order(:name).to_a
      @waiting = Notices.waiting_for(Current.user).to_a
      @flagged = Notices.flagged_for(Current.user).to_a
    end

    def new
      @values = {}
    end

    def create
      @values = group_params
      return render(:new, status: :unprocessable_entity) unless details_ok?
      return render(:agree) unless params[:confirming] == "1"

      code, symbol = currency
      @group = CreateGroup.call(user: Current.user, name: @values[:name], contribution_day: @values[:contribution_day],
        closed_circle: @values[:closed_circle], group_consent: params[:group_consent], currency_code: code,
        currency_symbol: symbol, ip: request.remote_ip)
      redirect_to mukando_group_path(@group), notice: "#{@group.name} is ready. Invite the members next.", status: :see_other
    rescue Mukando::Error => e
      @error = e.message
      render :agree, status: :unprocessable_entity
    end

    def show
      @book = group.book
      @cycle = group.open_cycle
      @keeper = group.keeper_member_id == me.id
      if @cycle
        @cycle_book = @book.cycle(@cycle)
        @month = @cycle_book.month(@cycle.current_month_index || 0)
        @position = @cycle_book.position(me) if @cycle.participant?(me)
      end
      @waiting = Notices.waiting_for(Current.user).where(mukando_entries: { group_id: group.id }).to_a
      @flagged = @keeper ? group.flagged_entries.includes(:group, :member, confirmations: :member).to_a : []
      @locations = @book.by_location
      @recent = group.entries.newest_first.limit(12).includes(:member, :from_location, :to_location, reverses: :member).to_a
      @members = group.active_members.includes(:user).to_a
      @invites = @keeper ? group.invites.live.order(:created_at).to_a : []
      # Waiting for me beyond entries: a swap someone asked me for, the keeper role offered to me.
      @swaps_for_me = @cycle ? @cycle.swaps.pending.where(with_member: me).includes(asked_by_member: :user).to_a : []
      @offer_for_me = group.keeper_offer_member_id == me.id
      @loans = @cycle_book ? @cycle_book.loans.reject(&:void?) : []
      if @position
        @share_out = @cycle_book.share_out
        @share_out_line = @share_out.line_for(me)
      end
    end

    private
      def group_params
        params.fetch(:group, {}).permit(:name, :contribution_day, :currency, :closed_circle).to_h.symbolize_keys
      end

      def currency
        found = CURRENCIES.find { it[1] == @values[:currency] } || CURRENCIES.first
        found.drop(1)
      end

      # Step 1 checks, so the agreement step only shows for a group that can be made.
      def details_ok?
        code, symbol = currency
        probe = Group.new(name: @values[:name], contribution_day: @values[:contribution_day].to_i, currency_code: code,
          currency_symbol: symbol, time_zone: "Africa/Harare", closed_circle_confirmed_at: Time.current, closed_circle_version: "-")
        @error = if !probe.valid? then probe.errors.full_messages.to_sentence
        elsif @values[:closed_circle] != "1" then "Tick the box to confirm the group is only for people you invite."
        end
        @error.nil?
      end
  end
end
