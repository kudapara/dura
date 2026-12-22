# Web Push for the installed PWA (RFC 8030 delivery, RFC 8291 message
# encryption, RFC 8292 VAPID), without a gem: OpenSSL already gives us
# everything. Push is a nice-to-have second channel next to email, so a push
# service that is down never fails a reminder that email could deliver.
#
# VAPID keys: VAPID_PRIVATE_KEY (base64url, 32 bytes) when the deployment sets
# it; otherwise a key derived from secret_key_base. Deriving keeps dev and
# existing deploys working with no new secret, and stays stable across deploys
# as long as the app's secret does. Changing the key retires every push
# subscription made under the old one: the push service refuses our messages
# to it. Each device swaps its subscription for one under the new key the
# next time its owner opens Dura (renew in lib/push.js).
module WebPush
  class Error < StandardError; end
  # The push service no longer knows this subscription (404/410): delete it.
  class Gone < Error; end

  TTL = 24.hours.to_i
  RECORD_SIZE = 4096
  SUBJECT = "mailto:noreply@dura.muchiround.com".freeze
  GROUP = "prime256v1"

  class << self
    # Sends one JSON payload to one subscription. Returns :ok, raises Gone
    # when the subscription is dead and Error for anything retryable.
    #
    # ttl is how long the push service may hold it for a phone that is off;
    # urgency (very-low, low, normal, high) is how hard it should try to wake
    # one; topic lets a later push replace an undelivered earlier one.
    def deliver(subscription, payload, ttl: TTL, urgency: "normal", topic: nil)
      raise Error, "not a push service" unless WebPushSubscription.push_service_url?(subscription.endpoint)

      uri = URI.parse(subscription.endpoint)
      body, headers = encrypt(payload, p256dh: subscription.p256dh, auth: subscription.auth)
      headers["TTL"] = ttl.to_i.to_s
      headers["Urgency"] = urgency
      headers["Topic"] = topic if topic.present?
      headers["Authorization"] = "vapid t=#{vapid_token(uri)}, k=#{vapid_public_key}"

      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = 5
      http.read_timeout = 5
      response = http.request(Net::HTTP::Post.new(uri.request_uri, headers).tap { |r| r.body = body })

      case response.code.to_i
      when 200, 201, 202 then :ok
      when 404, 410 then raise Gone, "subscription is gone"
      else raise Error, "push service answered #{response.code}"
      end
    rescue URI::InvalidURIError, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, Net::HTTPBadResponse => e
      raise Error, e.class.name
    end

    def configured? = true

    def vapid_public_key = b64url(vapid_key.public_key.to_octet_string(:uncompressed))

    # RFC 8291 aes128gcm. Returns [body, headers].
    def encrypt(message, p256dh:, auth:)
      group = OpenSSL::PKey::EC::Group.new(GROUP)
      ua_public = Base64.urlsafe_decode64(p256dh.to_s)
      auth_secret = Base64.urlsafe_decode64(auth.to_s)
      ua_point = OpenSSL::PKey::EC::Point.new(group, OpenSSL::BN.new(ua_public, 2))

      server = OpenSSL::PKey::EC.generate(GROUP)
      server_public = server.public_key.to_octet_string(:uncompressed)
      ecdh_secret = server.dh_compute_key(ua_point)

      ikm = hkdf(auth_secret, ecdh_secret, "WebPush: info\x00".b + ua_public + server_public, 32)
      salt = SecureRandom.random_bytes(16)
      cek = hkdf(salt, ikm, "Content-Encoding: aes128gcm\x00", 16)
      nonce = hkdf(salt, ikm, "Content-Encoding: nonce\x00", 12)

      cipher = OpenSSL::Cipher.new("aes-128-gcm").encrypt
      cipher.key = cek
      cipher.iv = nonce
      ciphertext = cipher.update(message.to_s.b + "\x02".b) + cipher.final

      body = salt + [ RECORD_SIZE ].pack("N") + [ server_public.bytesize ].pack("C") + server_public + ciphertext + cipher.auth_tag
      [ body, { "Content-Encoding" => "aes128gcm", "Content-Type" => "application/octet-stream" } ]
    rescue OpenSSL::OpenSSLError, ArgumentError => e
      raise Error, e.class.name
    end

    # ES256 VAPID token for one push service origin.
    def vapid_token(uri)
      header = b64url({ typ: "JWT", alg: "ES256" }.to_json)
      claims = b64url({ aud: "#{uri.scheme}://#{uri.host}", exp: 12.hours.from_now.to_i, sub: SUBJECT }.to_json)
      signing_input = "#{header}.#{claims}"
      "#{signing_input}.#{b64url(der_to_raw(vapid_key.dsa_sign_asn1(signing_input)))}"
    end

    def reset!
      @vapid_key = nil
    end

    private
      def vapid_key
        @vapid_key ||= begin
          raw = ENV["VAPID_PRIVATE_KEY"].presence
          bytes = raw ? Base64.urlsafe_decode64(raw) : hkdf("dura-web-push", Rails.application.secret_key_base.to_s, "vapid", 32)
          build_key(bytes)
        end
      end

      # OpenSSL 3 keys are immutable, so give it the private key and the public
      # point it derives as a SEC1 EC private key.
      def build_key(bytes)
        bn = OpenSSL::BN.new(bytes, 2)
        group = OpenSSL::PKey::EC::Group.new(GROUP)
        public_point = group.generator.mul(bn).to_octet_string(:uncompressed)
        der = OpenSSL::ASN1::Sequence([
          OpenSSL::ASN1::Integer(1),
          OpenSSL::ASN1::OctetString(bn.to_s(2)),
          OpenSSL::ASN1::ObjectId(GROUP, 0, :EXPLICIT),
          OpenSSL::ASN1::BitString(public_point, 1, :EXPLICIT)
        ]).to_der
        OpenSSL::PKey::EC.new(der)
      end

      def der_to_raw(der)
        OpenSSL::ASN1.decode(der).value.map { |int| int.value.to_s(2).rjust(32, "\x00") }.join
      end

      # HKDF-SHA256 (RFC 5869): extract then expand.
      def hkdf(salt, ikm, info, length)
        prk = OpenSSL::HMAC.digest("SHA256", salt, ikm)
        okm = +"".b
        block = +"".b
        counter = 1
        while okm.bytesize < length
          block = OpenSSL::HMAC.digest("SHA256", prk, block + info.b + counter.chr)
          okm << block
          counter += 1
        end
        okm.byteslice(0, length)
      end

      def b64url(bytes) = Base64.urlsafe_encode64(bytes, padding: false)
  end
end
