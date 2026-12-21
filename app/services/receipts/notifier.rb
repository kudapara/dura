module Receipts
  # Turbo Stream fan-out for receipt scans. Partials take only locals so they
  # render outside a request.
  class Notifier
    include ActionView::RecordIdentifier

    # Plain words for the coach thread and the email reply.
    def self.summary(scan)
      return scan.error.to_s if scan.failed?
      household = scan.household
      names = household.envelopes.where(id: scan.allocation.keys).pluck(:id, :name).to_h
      parts = scan.allocation.map { |envelope_id, cents| "#{names[envelope_id]} #{household.format_money(cents)}" }
      skipped = scan.items.count { |i| i.envelope_id.nil? }
      text = +"I read #{scan.title}: #{scan.items.size} #{"line".pluralize(scan.items.size)}, #{household.format_money(scan.items_total_cents)}."
      text << " Suggested: #{parts.to_sentence}." if parts.any?
      text << " #{skipped} #{"line".pluralize(skipped)} without an envelope." if skipped.positive?
      text << " Nothing is deducted until you confirm."
      text
    end

    def initialize(scan)
      @scan = scan
      @household = scan.household
    end

    def read_finished
      Turbo::StreamsChannel.broadcast_replace_to(@scan, target: dom_id(@scan, :body),
        partial: "receipt_scans/body", locals: { scan: @scan, household: @household })
      coach_card
      inbox
      ReceiptsMailer.read(@scan).deliver_later if @scan.source == "email"
      Notifications.publish(:receipt_read, subject: @scan, household: @household)
    end

    def confirmed
      Turbo::StreamsChannel.broadcast_replace_to(@scan, target: dom_id(@scan, :body),
        partial: "receipt_scans/body", locals: { scan: @scan, household: @household })
      inbox
    end

    def inbox
      Turbo::StreamsChannel.broadcast_replace_to(@household, :ledger, target: "receipt_inbox",
        partial: "receipt_scans/inbox", locals: { household: @household })
    end

    private
      def coach_card
        message = CoachMessage.find_by(receipt_scan: @scan, role: "assistant")
        return unless message
        message.update!(status: "done", content: self.class.summary(@scan))
        Turbo::StreamsChannel.broadcast_replace_to(@household, message.user, :coach,
          target: "coach_message_#{message.id}", partial: "coaches/message", locals: { message: message })
      end
  end
end
