# One note-only change to an entry: who made it, when, and what the note said
# before (encrypted, like the note itself). Append-only; see the migration.
class EntryNoteEdit < ApplicationRecord
  belongs_to :entry
  belongs_to :household
  belongs_to :user

  encrypts :previous_note
end
