# Whose money an entry was, when that is not the person who typed it in: one
# partner records the other's contribution to a savings goal. Additive and
# outside the ledger's meaning: postings, balances and IOUs ignore it. NULL
# means "the member who recorded it" (created_by), which is every existing row.
class AddAttributedToToEntries < ActiveRecord::Migration[8.1]
  def change
    add_reference :entries, :attributed_to, foreign_key: { to_table: :users }, index: { where: "attributed_to_id IS NOT NULL" }
  end
end
