# frozen_string_literal: true

require "administrate/base_dashboard"

class PasskeyDashboard < Administrate::BaseDashboard
  ATTRIBUTE_TYPES = {
    user: Field::BelongsTo,
    id: Field::Number,
    name: Field::String,
    credential_id: Field::String,
    public_key: Field::String.with_options(searchable: false),
    sign_count: Field::Number,
    created_at: Field::DateTime,
    updated_at: Field::DateTime,
  }.freeze

  COLLECTION_ATTRIBUTES = %i[
    id
    user
    name
    credential_id
    created_at
  ].freeze

  SHOW_PAGE_ATTRIBUTES = %i[
    user
    id
    name
    credential_id
    sign_count
    created_at
    updated_at
  ].freeze

  FORM_ATTRIBUTES = [].freeze

  def display_resource(passkey)
    "#{passkey.name} (##{passkey.id})"
  end
end
