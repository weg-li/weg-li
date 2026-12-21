# frozen_string_literal: true

class OauthAuthorizationCode < ApplicationRecord
  belongs_to :user

  scope :usable, -> { where(used_at: nil).where(expires_at: Time.current..) }
end
