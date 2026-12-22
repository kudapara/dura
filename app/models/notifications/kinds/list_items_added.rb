module Notifications
  module Kinds
    # Someone added to a shopping list. It reaches the phone of whoever is in
    # the shop: a person who ticked an item on that list in the last two
    # hours. For everyone else it is a line in the inbox, unless they ask for
    # every list. Item and list names are typed by people, so a push names
    # neither.
    class ListItemsAdded < Kind
      SHOPPING_WINDOW = 2.hours

      self.key = "list_items_added"
      self.category = "shopping"
      self.wait = 20.seconds
      self.bundle_window = 15.minutes
      self.ttl = 2.hours

      class << self
        def bundle_key(subject:, household:, actor:) = "list:#{subject.id}:#{actor&.id}"
        def dedup_key(subject, params = {}) = "#{key}:#{subject.id}:#{Array(params["item_ids"]).min}"

        def join(notification, _subject, params = {})
          ids = Array(notification.params["item_ids"]) | Array(params["item_ids"])
          notification.params = notification.params.merge("item_ids" => ids)
          notification.count = ids.size
        end
      end

      def icon = "basket"
      def visible? = subject.present? && !subject.archived_at? && items.any?

      def text
        return "#{who} added #{items.first.name.truncate(40)} to #{subject.name}" if items.one?
        "#{who} added #{items.size} items to #{subject.name}"
      end

      def path = routes.grocery_list_path(subject)
      def push_title = "#{who} added to your shopping list"
      def push_body(amounts:) = "#{pluralize(items.size, "more item")} while you shop."

      def push_for?(preference)
        preference.options["all_lists"] == true || shopping?
      end

      private
        # Items that are still on the list: one that was removed drops out.
        def items = @items ||= subject.items.where(id: Array(params["item_ids"])).order(:id).to_a

        def shopping?
          subject.items.where(ticked_by_id: user.id, ticked_at: (notification.bumped_at - SHOPPING_WINDOW)..).exists?
        end
    end
  end
end
