# Legal E-6: account closure (Users::Closure).
#
# * users.former_member_of_id marks a "former member" stand-in: a sign-in-less
#   user row that keeps a closed account's first name on the records it made in
#   one shared household (entries.created_by_id and friends are NOT NULL). One
#   per closed account per household, so nothing links the same person across
#   households. ON DELETE CASCADE: deleting the household deletes its stand-ins,
#   which is when the Privacy Notice says the first name goes.
# * consents loses its foreign key to users: the agreement records outlive the
#   account (Privacy Notice section 8, kept up to 3 years) and are purged by
#   Users::Closure.purge_expired_consents!. The rows hold no email address.
class AddAccountClosure < ActiveRecord::Migration[8.1]
  def change
    add_reference :users, :former_member_of, foreign_key: { to_table: :households, on_delete: :cascade }
    remove_foreign_key :consents, :users, on_delete: :cascade
  end
end
