# Sign in with Muchiround Visa (Logto OIDC).
#
# visa_sub is the Visa account's stable subject id, the only key a Visa
# sign-in is matched on. Email is a one-time hint for linking an existing
# account, and only when Visa says the email is verified.
#
# disabled_at switches an account off: no web sign-in (password, magic link
# or Visa) and no API tokens.
class AddVisaToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :visa_sub, :string
    add_index :users, :visa_sub, unique: true, where: "visa_sub IS NOT NULL"
    add_column :users, :disabled_at, :datetime
  end
end
