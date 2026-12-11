module Ledger
  # A note-only correction: the memo changes, the money does not.
  #
  # Moves, settles and write-offs have no amount to revise, so they are never
  # reversed just to fix a note (that would rewrite the ledger for a typo). The
  # note changes in place and an EntryNoteEdit row keeps who changed it, when
  # and the note it replaced, so the correction stays auditable. entries.note is
  # encrypted and never logged: the log line carries ids only (E-1, F-1).
  class EditNote < Base
    include ActionView::RecordIdentifier

    def initialize(household:, user:, entry_id:, note:)
      super(household:, user:)
      @entry_id, @note = entry_id, note
    end

    private
      def perform
        entry = household.entries.live.lock.find(@entry_id)
        unless entry.note_editable?
          raise Ledger::Error, "Only a move, a squared-up IOU or a forgiven debt has a note you can edit here."
        end
        note = @note.to_s.strip.presence
        raise Ledger::Error, "The note is too long (500 characters at most)." if note && note.length > 500
        return entry if entry.note == note

        entry.note_edits.create!(household: household, user: user, previous_note: entry.note)
        entry.update!(note: note)
        entry
      end

      # The entry's own row changes in every open list; this is not a new row,
      # so replace it rather than Base's prepend of a fresh entry.
      def after_commit(entry)
        ActiveRecord.after_all_transactions_commit do
          log(entry)
          Turbo::StreamsChannel.broadcast_replace_to([ household, :ledger ], target: dom_id(entry),
            partial: "entries/entry", locals: { entry: entry, household: household })
        end
      end

      def log(entry)
        Rails.logger.info({
          event: "ledger.note_edit", household_id: household.id, entry_id: entry.id,
          kind: entry.kind, user_id: user.id
        }.to_json)
      end
  end
end
