require "test_helper"

class ReceiptsMailboxTest < ActionMailbox::TestCase
  setup do
    @household = create_household
    @user = owner_of(@household)
    @membership = @household.memberships.find_by!(user: @user)
    @address = @membership.receipt_email_address
  end

  def receipt_mail(to: @address, from: "someone@example.org", attach: true, auth: nil, **headers)
    Mail.new do
      from from
      to to
      subject "Your receipt"
      headers.each { |k, v| header[k] = v }
      header["Authentication-Results"] = auth if auth
      if attach
        text_part { body "See attached" }
        add_file filename: "receipt.png", content: File.binread(Rails.root.join("test/fixtures/files/receipt.png"))
      else
        body "OK Mart\nBread 1.20\nMilk 1.50\nTotal 2.70"
      end
    end
  end

  test "the address is private, plus-addressed and on the receipts domain" do
    assert_match(/\Areceipts\+[a-z0-9]{20}@dura\.muchiround\.com\z/, @address)
    assert_equal @address, @membership.reload.receipt_email_address, "stable once made"
  end

  test "an attachment to my address becomes a scan for my household, waiting to be read" do
    assert_enqueued_with(job: Receipts::ReadJob) do
      receive_inbound_email_from_source(receipt_mail.to_s)
    end
    scan = @household.receipt_scans.last
    assert_equal "email", scan.source
    assert_equal @user, scan.user
    assert scan.image.attached?
    assert scan.reading?
  end

  test "a forwarded e-receipt without attachments is read from the text" do
    receive_inbound_email_from_source(receipt_mail(attach: false).to_s)
    scan = @household.receipt_scans.last
    assert_not scan.image.attached?
    assert_match "Bread 1.20", scan.email_text
  end

  test "the token is found in Cc too (forwarding to several people)" do
    mail = receipt_mail(to: "partner@example.org")
    mail.cc = @address
    receive_inbound_email_from_source(mail.to_s)
    assert_equal 1, @household.receipt_scans.count
  end

  test "an unknown or retired token is dropped without a scan" do
    old = @address
    @membership.regenerate_receipt_email_token!
    receive_inbound_email_from_source(receipt_mail(to: old).to_s)
    receive_inbound_email_from_source(receipt_mail(to: "receipts+zzzzzzzzzzzzzzzzzzzz@dura.muchiround.com").to_s)
    assert_equal 0, ReceiptScan.count
  end

  test "mail without a token is matched to a verified sender only" do
    from = @user.email_address
    domain = from.split("@").last
    receive_inbound_email_from_source(receipt_mail(to: "receipts@dura.muchiround.com", from: from).to_s)
    assert_equal 0, ReceiptScan.count, "unverified sender"

    forged = "evil.example; dkim=pass header.d=#{domain}"
    receive_inbound_email_from_source(receipt_mail(to: "receipts@dura.muchiround.com", from: from, auth: forged).to_s)
    assert_equal 0, ReceiptScan.count, "results not written by our server are ignored"

    ours = "mail.dura.muchiround.com; dkim=pass header.d=#{domain} header.s=s1; spf=pass"
    receive_inbound_email_from_source(receipt_mail(to: "receipts@dura.muchiround.com", from: from, auth: ours).to_s)
    assert_equal 1, @household.receipt_scans.count
  end

  test "mail for other addresses goes to the backstop" do
    inbound = receive_inbound_email_from_source(receipt_mail(to: "postmaster@dura.muchiround.com").to_s)
    assert inbound.delivered?
    assert_equal 0, ReceiptScan.count
  end

  test "non-receipt attachments are ignored" do
    mail = Mail.new(from: "a@example.org", to: @address, subject: "zip") do
      add_file filename: "archive.zip", content: "PK\x03\x04"
    end
    receive_inbound_email_from_source(mail.to_s)
    assert_equal 0, ReceiptScan.count
  end
end
