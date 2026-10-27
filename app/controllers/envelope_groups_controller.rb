# Envelope groups on the web (the /arrange page, BRIEF R5-R7): create, rename
# and delete. Each saves at once. Group order and which envelopes are in which
# group are saved with the rest of the arrangement by Done (ArrangementsController).
# Groups load only through Current.household, so another household's id is a 404.
#
# With JavaScript these answer with Turbo Streams that patch the page in place,
# so moves not yet saved with Done survive; without it, they redirect back.
class EnvelopeGroupsController < ApplicationController
  before_action :set_group, only: %i[update destroy]

  def create
    @group = Current.household.envelope_groups.new(name: params.dig(:envelope_group, :name))
    saved = @group.save
    respond_to do |format|
      format.turbo_stream { render status: saved ? :ok : :unprocessable_entity }
      format.html do
        if saved
          redirect_to arrangement_path(anchor: "arrange-group-#{@group.id}"), notice: "Made the #{@group.name} group.", status: :see_other
        else
          redirect_to arrangement_path(anchor: "groups"), alert: "Group name #{@group.errors[:name].to_sentence}.", status: :see_other
        end
      end
    end
  end

  def update
    saved = @group.update(name: params.dig(:envelope_group, :name))
    respond_to do |format|
      format.turbo_stream { render status: saved ? :ok : :unprocessable_entity }
      format.html do
        if saved
          redirect_to arrangement_path(anchor: "arrange-group-#{@group.id}"), notice: "Renamed to #{@group.name}.", status: :see_other
        else
          redirect_to arrangement_path(anchor: "arrange-group-#{@group.id}"), alert: "Group name #{@group.errors[:name].to_sentence}.", status: :see_other
        end
      end
    end
  end

  # Never deletes or archives envelopes (R7): the ones in it become ungrouped.
  def destroy
    @group.destroy!
    respond_to do |format|
      format.turbo_stream
      format.html do
        redirect_to arrangement_path(anchor: "groups"),
          notice: "Deleted the #{@group.name} group. Its envelopes are under Other.", status: :see_other
      end
    end
  end

  private
    def set_group
      @group = Current.household.envelope_groups.find(params[:id])
    end
end
