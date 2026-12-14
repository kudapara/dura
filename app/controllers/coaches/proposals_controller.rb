module Coaches
  # Confirm or put off a card of changes the coach drafted (PRD §8.7). Only
  # the person it was drafted for, in the household it was drafted in, can
  # see or answer it: anything else is a 404. Confirming runs the normal
  # services as Current.user (CoachProposal#confirm!), once, however many
  # times the button is tapped. No AI call happens here, so the coach's
  # daily limit doesn't apply.
  class ProposalsController < ApplicationController
    before_action :set_proposal

    def confirm
      @proposal.confirm!
      @effects = effects_for(@proposal)
      respond
    end

    def dismiss
      @proposal.dismiss!
      respond
    end

    private
      def set_proposal
        @proposal = CoachProposal.where(household: Current.household, user: Current.user).find(params[:id])
      end

      def respond
        respond_to do |format|
          format.turbo_stream { render :update }
          format.html { redirect_to coach_path(anchor: "coach_proposal_#{@proposal.id}"), status: :see_other }
        end
      end

      def effects_for(proposal)
        return [ [ "sfx", 0, "thud" ] ] unless proposal.confirmed?
        effects = [ [ "sfx", 0, "chaching" ] ]
        effects << [ "toast", 300, "Done. #{proposal.results.size} change#{"s" if proposal.results.size > 1} saved." ]
        effects
      end
  end
end
