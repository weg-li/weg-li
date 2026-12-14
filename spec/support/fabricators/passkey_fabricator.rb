# frozen_string_literal: true

Fabricator(:passkey) do
  user
  name "Test Passkey"
  credential_id { SecureRandom.urlsafe_base64(32) }
  public_key "test-public-key"
end
