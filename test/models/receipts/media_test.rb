require "test_helper"

# Receipts::Media: the one gate for receipt files. Types are read from the
# bytes, never from the browser's claim or the file name.
class Receipts::MediaTest < ActiveSupport::TestCase
  setup do
    @household = create_household
    @user = owner_of(@household)
  end

  def fixture(name) = file_fixture(name).binread

  def upload(name, claimed_type = "image/png")
    Rack::Test::UploadedFile.new(file_fixture(name), claimed_type)
  end

  def direct_blob(name, claimed_type = "image/png")
    ActiveStorage::Blob.create_and_upload!(io: file_fixture(name).open, filename: name, content_type: claimed_type, identify: false)
  end

  test "sniffs every accepted type from the first bytes" do
    assert_equal "image/jpeg", Receipts::Media.sniff(fixture("receipt.jpg"))
    assert_equal "image/png", Receipts::Media.sniff(fixture("receipt.png"))
    assert_equal "image/webp", Receipts::Media.sniff(fixture("receipt.webp"))
    assert_equal "image/heif", Receipts::Media.sniff(fixture("receipt.heif"))
    assert_equal "image/heic", Receipts::Media.sniff(fixture("broken.heic"))
    assert_equal "application/pdf", Receipts::Media.sniff(fixture("receipt.pdf"))
  end

  test "anything else sniffs as nil" do
    assert_nil Receipts::Media.sniff(fixture("notes.txt"))
    assert_nil Receipts::Media.sniff("GIF89a\x01\x00")
    assert_nil Receipts::Media.sniff("<html><body>")
    assert_nil Receipts::Media.sniff("")
    # An ISO-BMFF file that isn't HEIF (an MP4 video).
    assert_nil Receipts::Media.sniff("\x00\x00\x00\x18ftypisom\x00\x00\x02\x00")
  end

  test "an upload is stored with the sniffed type, not the claimed one" do
    attachable = Receipts::Media.attachable(upload("receipt.jpg", "application/pdf"))
    assert_equal "image/jpeg", attachable[:content_type]
    assert_equal "receipt.jpg", attachable[:filename]
    assert_equal false, attachable[:identify]
  end

  test "a text file claiming to be a photo is refused" do
    error = assert_raises(Receipts::Media::Invalid) { Receipts::Media.attachable(upload("notes.txt", "image/png")) }
    assert_match "isn't a photo (JPEG, PNG, WebP, HEIC) or a PDF", error.message
  end

  test "a direct upload gets its sniffed type, and a spoofed one is refused" do
    blob = direct_blob("receipt.pdf", "image/png")
    assert_equal blob.id, Receipts::Media.attachable(blob.signed_id).id
    assert_equal "application/pdf", blob.reload.content_type

    spoofed = direct_blob("notes.txt", "image/jpeg")
    assert_raises(Receipts::Media::Invalid) { Receipts::Media.attachable(spoofed.signed_id) }
  end

  test "a direct upload that is already attached somewhere is refused (no borrowing someone's file)" do
    blob = direct_blob("receipt.png")
    other = create_household(name: "Other")
    other.receipt_scans.create!(user: owner_of(other), source: "camera", status: "ready", pages: [ blob ])
    error = assert_raises(Receipts::Media::Invalid) { Receipts::Media.attachable(blob.signed_id) }
    assert_match "already used", error.message
  end

  test "a bad or expired signed id is refused with a message" do
    error = assert_raises(Receipts::Media::Invalid) { Receipts::Media.attachable("nope") }
    assert_match "expired", error.message
  end

  test "files over the size limit are refused" do
    big = StringIO.new(fixture("receipt.png") + ("\x00" * (Receipts::Media::MAX_BYTES + 1 - fixture("receipt.png").bytesize)))
    error = assert_raises(Receipts::Media::Invalid) { Receipts::Media.attachable({ io: big, filename: "big.png" }) }
    assert_match "over 15 MB", error.message

    blob = direct_blob("receipt.png")
    blob.update_columns(byte_size: Receipts::Media::MAX_BYTES + 1)
    assert_raises(Receipts::Media::Invalid) { Receipts::Media.attachable(blob.signed_id) }
  end

  test "more than MAX_PAGES files for one receipt are refused" do
    files = Array.new(Receipts::Media::MAX_PAGES + 1) { upload("receipt.png") }
    error = assert_raises(Receipts::Media::Invalid) { Receipts::Media.attachables(files) }
    assert_equal "A receipt can have up to #{Receipts::Media::MAX_PAGES} pages.", error.message
  end

  test "HEIF that libvips can open is accepted" do
    attachable = Receipts::Media.attachable(upload("receipt.heif", ""))
    assert_equal "image/heif", attachable[:content_type]
  end

  test "HEIC this server can't open is refused with a way out, not stored" do
    error = assert_raises(Receipts::Media::Invalid) { Receipts::Media.attachable(upload("broken.heic", "image/heic")) }
    assert_match "can't open HEIC photos on this server", error.message
    assert_match "JPEG", error.message
  end

  test "HEIF is converted to a stripped JPEG for the model" do
    jpeg = Receipts::Media.jpeg_for_reading(file_fixture("receipt.heif").to_s)
    assert_equal "image/jpeg", Receipts::Media.sniff(File.binread(jpeg.path, 16))
  ensure
    jpeg&.close!
  end

  test "file names are cleaned and given the sniffed extension" do
    assert_equal "receipt.pdf", Receipts::Media.safe_filename("../../etc/receipt.exe", "application/pdf")
    assert_equal "script.jpg", Receipts::Media.safe_filename("<script>", "image/jpeg")
    assert_equal "receipt.png", Receipts::Media.safe_filename(nil, "image/png")
    assert_equal "IMG 0042.heic", Receipts::Media.safe_filename("IMG 0042.HEIC", "image/heic")
  end

  test "models validate type, size and count of what is attached" do
    scan = @household.receipt_scans.new(user: @user, source: "camera")
    (Receipts::Media::MAX_PAGES + 1).times { scan.pages.attach(io: file_fixture("receipt.png").open, filename: "r.png", content_type: "image/png", identify: false) }
    assert_not scan.valid?
    assert_includes scan.errors[:pages], "can have up to #{Receipts::Media::MAX_PAGES} files"

    entry = spend!(@household, env(@household, "Groceries"), 100)
    entry.receipts.attach(io: file_fixture("notes.txt").open, filename: "n.txt", content_type: "text/plain", identify: false)
    assert_not entry.valid?
    assert_includes entry.errors[:receipts], "must be #{Receipts::Media::LABEL}"
  end

  test "an older receipt file of another image type stays valid" do
    scan = @household.receipt_scans.new(user: @user, source: "camera", status: "ready")
    scan.pages.attach(io: file_fixture("receipt.png").open, filename: "old.gif", content_type: "image/gif", identify: false)
    assert scan.valid?, "a GIF stored before the gate must not block a confirm"
  end

  test "a scan needs pages or email text" do
    scan = @household.receipt_scans.new(user: @user, source: "camera")
    assert_not scan.valid?
    assert_includes scan.errors[:pages], "are missing"
  end
end
