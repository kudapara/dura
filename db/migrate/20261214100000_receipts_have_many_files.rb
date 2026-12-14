# Receipts become lists: an entry can carry several receipt files and a
# receipt scan several pages. The attachment rows keep their blobs; only the
# attachment name changes (has_one_attached :receipt -> has_many_attached
# :receipts, :image -> :pages).
class ReceiptsHaveManyFiles < ActiveRecord::Migration[8.1]
  RENAMES = [ %w[Entry receipt receipts], %w[ReceiptScan image pages] ].freeze

  def up
    RENAMES.each do |type, from, to|
      execute "UPDATE active_storage_attachments SET name = #{quote(to)} WHERE record_type = #{quote(type)} AND name = #{quote(from)}"
    end
  end

  def down
    RENAMES.each do |type, from, to|
      execute "UPDATE active_storage_attachments SET name = #{quote(from)} WHERE record_type = #{quote(type)} AND name = #{quote(to)}"
    end
  end

  private
    def quote(value) = connection.quote(value)
end
