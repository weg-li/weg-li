# frozen_string_literal: true

class Passkey < ApplicationRecord
  belongs_to :user

  validates :credential_id, :public_key, :name, presence: true
  validates :credential_id, uniqueness: true
  validates :name, length: { maximum: 100 }
end
