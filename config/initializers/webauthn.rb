# frozen_string_literal: true

WebAuthn.configure do |config|
  config.allowed_origins = [
    ENV.fetch("WEBAUTHN_ORIGIN", Rails.env.production? ? "https://www.weg.li" : "http://localhost:3000"),
  ]
  config.rp_id = ENV.fetch("WEBAUTHN_RP_ID", Rails.env.production? ? "weg.li" : "localhost")
  config.rp_name = "weg.li"
end
