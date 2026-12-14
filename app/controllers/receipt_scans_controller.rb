# Receipt scans: photograph (or pick) a receipt, let the vision model suggest
# an envelope per line, then a person checks and confirms. Nothing touches the
# ledger until #update (Receipts::Confirm).
class ReceiptScansController < ApplicationController
  include ActiveStorage::SetCurrent

  before_action :set_scan, only: %i[show update destroy image retry]

  def new
  end

  # Files come as direct uploads (`signed_ids[]`, from the scan controller)
  # or multipart (`images[]` from the no-JS form, `image` from older
  # clients). `mode` is "pages" (one receipt, the default) or "separate".
  def create
    scans = Receipts::Intake.call(household: Current.household, user: Current.user, files: files_param,
      source: coach? ? "coach" : "camera", mode: coach? ? "pages" : params[:mode])
    @scan = scans.first
    if coach?
      coach_reply
    elsif request.format.json?
      url = scans.one? ? receipt_scan_path(@scan) : root_path
      render json: { url: url, count: scans.size, scans: scans.map { |s| receipt_scan_path(s) } }, status: :created
    elsif scans.one?
      redirect_to receipt_scan_path(@scan), status: :see_other
    else
      redirect_to root_path, notice: "Reading #{scans.size} receipts. They wait under \"To check\".", status: :see_other
    end
  rescue Receipts::Media::Invalid, Receipts::Intake::LimitReached => e
    refuse(e.message)
  end

  def show
    @snapshot = Ledger::Snapshot.new(Current.household)
    @envelopes = @snapshot.spendable
  end

  def update
    entries = Receipts::Confirm.call(scan: @scan, user: Current.user,
      lines: lines_param, paid_with: params.dig(:receipt, :paid_with))
    Receipts::Notifier.new(@scan.reload).confirmed
    flash[:effects] = effects_for(entries).to_json
    redirect_to root_path, status: :see_other
  rescue Ledger::Error => e
    @error = e.message
    @snapshot = Ledger::Snapshot.new(Current.household)
    @envelopes = @snapshot.spendable
    @lines = lines_param
    render :show, status: :unprocessable_entity
  end

  def destroy
    @scan.update!(status: "discarded") if @scan.open?
    Receipts::Notifier.new(@scan).inbox
    redirect_to root_path, notice: "Receipt discarded. Nothing was deducted.", status: :see_other
  end

  def retry
    if @scan.failed? && @scan.readable?
      @scan.update!(status: "reading", error: nil)
      Receipts::ReadJob.perform_later(@scan.id)
    end
    redirect_to receipt_scan_path(@scan), status: :see_other
  end

  # Tenancy-checked, then a 5-minute signed URL (same rule as entry receipts).
  # `page` is the attachment id of one page (default the first). Photos are
  # served as stripped WebP variants, PDFs as they are.
  def image
    pages = @scan.pages_attachments.includes(:blob).order(:id)
    page = params[:page].present? ? pages.find(params[:page]) : pages.first
    raise ActiveRecord::RecordNotFound unless page
    file = Receipts::Media.image?(page.blob.content_type) && page.variable? ? page.variant(:full).processed : page
    response.headers["Cache-Control"] = "private, no-store"
    redirect_to file.url(expires_in: 5.minutes, disposition: :inline), allow_other_host: true
  end

  private
    def set_scan
      @scan = Current.household.receipt_scans.find(params[:id])
    end

    def coach? = params[:source] == "coach"

    def files_param
      signed = Array(params[:signed_ids]).select { |v| v.is_a?(String) }
      uploads = (Array(params[:images]) + Array(params[:image])).select { |f| f.respond_to?(:read) }
      signed + uploads
    end

    def lines_param
      raw = params.dig(:receipt, :lines)
      raw = raw.to_unsafe_h.values if raw.respond_to?(:to_unsafe_h)
      Array(raw).map { |l| l.to_h.slice("name", "amount", "envelope_id") }
    end

    def refuse(message)
      if coach?
        @limited = CoachMessage.new(role: "assistant", status: "error", content: message)
        render "coaches/messages/limited", formats: :turbo_stream, status: :unprocessable_entity
      elsif request.format.json?
        render json: { error: message }, status: :unprocessable_entity
      else
        redirect_to root_path, alert: message, status: :see_other
      end
    end

    def coach_reply
      @question = CoachMessage.create!(household: Current.household, user: Current.user, role: "user",
        status: "done", content: "Here's a receipt.", receipt_scan: @scan)
      @reply = CoachMessage.create!(household: Current.household, user: Current.user, role: "assistant",
        status: "pending", receipt_scan: @scan)
      render "coaches/messages/create", formats: :turbo_stream
    end

    def effects_for(entries)
      fmt = ->(c) { Current.household.format_money(c) }
      parts = entries.map { |e| "#{e.spend.budget_envelope.name} #{fmt.(e.spend.amount_cents)}" }
      [ [ "sfx", 0, "chaching" ], [ "toast", 300, "Receipt recorded: #{parts.to_sentence}" ] ]
    end
end
