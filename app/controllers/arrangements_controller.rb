# The Arrange page (BRIEF R9-R11, groups R5-R7): put the household's envelopes
# in order and into groups, and pick your own table style. The arrangement is
# saved in one request, one transaction (Envelopes::Arrange). Household-scoped
# like every table controller, so only members of Current.household get here,
# and ids resolve through it. Creating, renaming and deleting a group are their
# own requests (EnvelopeGroupsController) and save at once.
class ArrangementsController < ApplicationController
  NUDGE = /\A(g?)(\d+):(up|down)\z/
  STALE = "The envelopes changed. Here's the latest.".freeze

  def show
    load_arrangement
  end

  # "Done" submits the arrangement as it stands: groups[i][id] and
  # groups[i][envelope_ids][] in order, then ungrouped_envelope_ids[] ("Other").
  # Without any groups only the flat list goes (ungrouped_envelope_ids[] or
  # envelope_ids[]), and existing groups are left alone.
  # Without JavaScript the up/down buttons submit too (`nudge` = "<id>:up|down"
  # for an envelope, "g<id>:up|down" for a group): the arrangement is saved
  # with that one step applied and the page comes back, so the fallback works.
  def update
    groups, ungrouped = submitted
    nudge = params[:nudge].to_s.match(NUDGE)
    groups, ungrouped = nudged(groups, ungrouped, nudge) if nudge

    if groups
      Envelopes::Arrange.call(household: Current.household, groups: groups, ungrouped_ids: ungrouped)
    else
      Envelopes::Arrange.call(household: Current.household, envelope_ids: ungrouped)
    end
    if nudge
      redirect_to arrangement_path(anchor: "#{nudge[1].present? ? "arrange-group" : "arrange"}-#{nudge[2]}"), status: :see_other
    else
      redirect_to root_path, notice: groups ? "Saved the order and the groups." : "Saved the order.", status: :see_other
    end
  rescue Envelopes::Arrange::Stale
    stale!
  rescue Envelopes::Arrange::Invalid
    # A group another member deleted meanwhile looks like a foreign one; on
    # the web that's a stale page, not a bad request. Foreign envelopes stay 422.
    group_ids = Array(groups).map { it[:id].to_s.to_i }.select(&:positive?)
    return stale! if (group_ids - Current.household.envelope_groups.ids).any?
    head :unprocessable_entity
  end

  private
    def load_arrangement
      @groups = Current.household.envelope_groups.ordered.to_a
      envelopes = Current.household.envelopes.spendable.ordered.to_a
      @buckets = @groups.map { |g| [ g, envelopes.select { it.envelope_group_id == g.id } ] }
      @other = envelopes.select { it.envelope_group_id.nil? }
    end

    # R10: show the latest arrangement with the message; nothing was written.
    def stale!
      load_arrangement
      flash.now[:alert] = STALE
      render :show, status: :conflict
    end

    # [groups or nil, ungrouped ids]. Groups come from the form as an
    # index-keyed hash (groups[0][id]); an empty group has no envelope_ids.
    def submitted
      raw = params[:groups]
      groups = if raw.respond_to?(:to_unsafe_h)
        raw.to_unsafe_h.sort_by { |k, _| k.to_s.to_i }.map do |_, g|
          g = g.is_a?(Hash) ? g.symbolize_keys : {}
          { id: g[:id], envelope_ids: Array(g[:envelope_ids]).compact_blank }
        end
      end
      [ groups, params[:ungrouped_envelope_ids] || params[:envelope_ids] ]
    end

    # One step for one envelope or group. An envelope at the top of a group
    # moves to the end of the group above ("Other" counts as the last group);
    # at the bottom, to the start of the next one. Same rule as the buttons
    # with JavaScript (arrange_controller.js).
    def nudged(groups, ungrouped, nudge)
      return [ groups, ungrouped ] unless ungrouped.nil? || ungrouped.is_a?(Array)
      group_nudge, id, direction = nudge[1].present?, nudge[2], nudge[3]
      groups = groups&.map { |g| g.merge(envelope_ids: g[:envelope_ids].map(&:to_s)) }
      buckets = Array(groups).map { it[:envelope_ids] } + [ Array(ungrouped).map(&:to_s) ]

      if group_nudge
        index = Array(groups).index { it[:id].to_s == id } or return [ groups, ungrouped ]
        swap!(groups, index, direction)
      else
        b = buckets.index { it.include?(id) } or return [ groups, ungrouped ]
        list = buckets[b]
        i = list.index(id)
        if direction == "up" && i.zero?
          buckets[b - 1].push(list.delete_at(i)) if b.positive?
        elsif direction == "down" && i == list.size - 1
          buckets[b + 1].unshift(list.delete_at(i)) if b < buckets.size - 1
        else
          swap!(list, i, direction)
        end
      end
      [ groups, buckets.last ]
    end

    def swap!(list, index, direction)
      other = direction == "up" ? index - 1 : index + 1
      list[index], list[other] = list[other], list[index] if other.between?(0, list.size - 1)
    end
end
