module Groceries
  # Live lists between members: after the outermost commit, every open copy
  # of the list (and the lists page) gets the new summary and items over the
  # signed per-household stream [household, :groceries], like the ledger's
  # [household, :ledger]. Partials take only locals, so they render outside a
  # request; whose-claim wording is done in the browser (grocery controller),
  # never by rendering per viewer. Nothing is sent on rollback.
  class Broadcaster
    include ActionView::RecordIdentifier

    def self.after_commit(list, actor: nil, message: nil)
      ActiveRecord.after_all_transactions_commit { new(list, actor: actor, message: message).broadcast }
    end

    def initialize(list, actor: nil, message: nil)
      @list = list
      @actor = actor
      @message = message
    end

    def broadcast
      list = @list.household.grocery_lists.includes(:envelope).find_by(id: @list.id) or return
      household = list.household
      stream = [ household, :groceries ]
      locals = { list: list, household: household, summary: Groceries::Summary.new(list) }
      Turbo::StreamsChannel.broadcast_replace_to(*stream, target: dom_id(list, :summary),
        partial: "grocery_lists/summary", locals: locals)
      Turbo::StreamsChannel.broadcast_replace_to(*stream, target: dom_id(list, :items),
        partial: "grocery_lists/items", locals: locals)
      Turbo::StreamsChannel.broadcast_replace_to(*stream, target: dom_id(list, :card),
        partial: "grocery_lists/card", locals: locals)
      if @actor && @message
        Turbo::StreamsChannel.broadcast_action_to(*stream, action: "partner_toast",
          attributes: { "data-actor-id": @actor.id, "data-message": "#{@actor.display_name} #{@message}" })
      end
    end
  end
end
