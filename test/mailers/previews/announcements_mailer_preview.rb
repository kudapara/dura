# Preview at /rails/mailers. Built from the dev database; nothing is saved.
class AnnouncementsMailerPreview < ActionMailer::Preview
  def product_update_2026_10
    AnnouncementsMailer.product_update_2026_10(User.order(:id).first, reply_to: "hello@example.com")
  end

  def product_update_2026_12
    AnnouncementsMailer.product_update_2026_12(User.order(:id).first, reply_to: "hello@example.com")
  end
end
