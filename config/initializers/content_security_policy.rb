# CSP compatible with importmap (nonce'd inline importmap + module scripts).
Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :self
    policy.font_src    :self, "https://fonts.gstatic.com"
    policy.img_src     :self, :data, :blob, *([ ENV["STORAGE_HOST"] ].compact)
    policy.object_src  :none
    policy.script_src  :self
    policy.style_src   :self, "https://fonts.googleapis.com", :unsafe_inline
    policy.connect_src :self, *([ ENV["STORAGE_HOST"] ].compact)
    policy.media_src   :self
    policy.frame_ancestors :none
    policy.base_uri :self
    policy.form_action :self
    policy.worker_src :self
    policy.manifest_src :self
  end

  config.content_security_policy_nonce_generator = ->(request) { request.session.id.to_s.presence || SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src]
  config.content_security_policy_nonce_auto = true
end
