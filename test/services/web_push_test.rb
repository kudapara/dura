require "test_helper"

# Web Push without a gem: the aes128gcm payload must decrypt with the
# subscription's own private key, and the VAPID token must be a real ES256 JWT.
class WebPushTest < ActiveSupport::TestCase
  GROUP = "prime256v1"

  setup do
    @client = OpenSSL::PKey::EC.generate(GROUP)
    @p256dh = b64(@client.public_key.to_octet_string(:uncompressed))
    @auth_bytes = SecureRandom.random_bytes(16)
  end

  def b64(bytes) = Base64.urlsafe_encode64(bytes, padding: false)

  # RFC 5869, written out again on purpose: the test must not share the code's
  # mistake by sharing its math.
  def hkdf(salt, ikm, info, length)
    prk = OpenSSL::HMAC.digest("SHA256", salt, ikm)
    out = +"".b
    block = +"".b
    counter = 1
    while out.bytesize < length
      block = OpenSSL::HMAC.digest("SHA256", prk, block + info + counter.chr)
      out << block
      counter += 1
    end
    out.byteslice(0, length)
  end

  test "the encrypted body decrypts with the device's key and says what was sent" do
    message = { title: "Rent due today", body: "Still due · Groceries" }.to_json
    body, headers = WebPush.encrypt(message, p256dh: @p256dh, auth: b64(@auth_bytes))

    assert_equal "aes128gcm", headers["Content-Encoding"]
    salt = body.byteslice(0, 16)
    assert_equal 4096, body.byteslice(16, 4).unpack1("N")
    idlen = body.byteslice(20, 1).unpack1("C")
    assert_equal 65, idlen
    server_public = body.byteslice(21, idlen)
    ciphertext = body.byteslice(21 + idlen, body.bytesize - 21 - idlen - 16)
    tag = body.byteslice(-16, 16)

    server_point = OpenSSL::PKey::EC::Point.new(OpenSSL::PKey::EC::Group.new(GROUP), OpenSSL::BN.new(server_public, 2))
    ecdh = @client.dh_compute_key(server_point)
    ikm = hkdf(@auth_bytes, ecdh, "WebPush: info\x00".b + @client.public_key.to_octet_string(:uncompressed) + server_public, 32)
    cek = hkdf(salt, ikm, "Content-Encoding: aes128gcm\x00", 16)
    nonce = hkdf(salt, ikm, "Content-Encoding: nonce\x00", 12)

    decipher = OpenSSL::Cipher.new("aes-128-gcm").decrypt
    decipher.key = cek
    decipher.iv = nonce
    decipher.auth_tag = tag
    plain = decipher.update(ciphertext) + decipher.final

    assert_equal message, plain.delete_suffix("\x02").force_encoding(Encoding::UTF_8)
  end

  test "a tampered body does not decrypt cleanly" do
    _body, = WebPush.encrypt("hello", p256dh: @p256dh, auth: b64(@auth_bytes))
    tampered = _body.dup
    tampered.setbyte(-1, tampered.getbyte(-1) ^ 0xFF)
    tag = tampered.byteslice(-16, 16)
    salt = tampered.byteslice(0, 16)
    idlen = tampered.byteslice(20, 1).unpack1("C")
    server_public = tampered.byteslice(21, idlen)
    ciphertext = tampered.byteslice(21 + idlen, tampered.bytesize - 21 - idlen - 16)

    ecdh = @client.dh_compute_key(OpenSSL::PKey::EC::Point.new(OpenSSL::PKey::EC::Group.new(GROUP), OpenSSL::BN.new(server_public, 2)))
    ikm = hkdf(@auth_bytes, ecdh, "WebPush: info\x00".b + @client.public_key.to_octet_string(:uncompressed) + server_public, 32)
    cek = hkdf(salt, ikm, "Content-Encoding: aes128gcm\x00", 16)
    nonce = hkdf(salt, ikm, "Content-Encoding: nonce\x00", 12)
    decipher = OpenSSL::Cipher.new("aes-128-gcm").decrypt
    decipher.key = cek
    decipher.iv = nonce
    decipher.auth_tag = tag

    assert_raises(OpenSSL::Cipher::CipherError) { decipher.update(ciphertext) + decipher.final }
  end

  test "the VAPID token is an ES256 JWT for the push service's origin" do
    uri = URI.parse("https://push.example.com/send/abc")
    token = WebPush.vapid_token(uri)
    header_b64, claims_b64, signature_b64 = token.split(".")
    header = JSON.parse(Base64.urlsafe_decode64(header_b64))
    claims = JSON.parse(Base64.urlsafe_decode64(claims_b64))

    assert_equal({ "typ" => "JWT", "alg" => "ES256" }, header)
    assert_equal "https://push.example.com", claims["aud"]
    assert claims["exp"] > Time.current.to_i
    assert claims["sub"].start_with?("mailto:")

    public_key = OpenSSL::PKey::EC.new(OpenSSL::ASN1::Sequence([
      OpenSSL::ASN1::Sequence([ OpenSSL::ASN1::ObjectId("id-ecPublicKey"), OpenSSL::ASN1::ObjectId(GROUP) ]),
      OpenSSL::ASN1::BitString(OpenSSL::PKey::EC::Point.new(OpenSSL::PKey::EC::Group.new(GROUP),
        OpenSSL::BN.new(Base64.urlsafe_decode64(WebPush.vapid_public_key), 2)).to_octet_string(:uncompressed))
    ]).to_der)
    raw = Base64.urlsafe_decode64(signature_b64)
    der = OpenSSL::ASN1::Sequence([ OpenSSL::ASN1::Integer(OpenSSL::BN.new(raw.byteslice(0, 32), 2)),
                                   OpenSSL::ASN1::Integer(OpenSSL::BN.new(raw.byteslice(32, 32), 2)) ]).to_der
    assert public_key.dsa_verify_asn1("#{header_b64}.#{claims_b64}", der)
  end

  test "a broken subscription raises a retryable error, never a crash" do
    assert_raises(WebPush::Error) do
      WebPush.encrypt("hi", p256dh: "not-a-key", auth: b64(@auth_bytes))
    end
  end
end
