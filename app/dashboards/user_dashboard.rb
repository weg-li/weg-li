require "administrate/base_dashboard"

class UserDashboard < Administrate::BaseDashboard
  # ATTRIBUTE_TYPES
  # a hash that describes the type of each of the model's fields.
  #
  # Each different type represents an Administrate::Field object,
  # which determines how the attribute is displayed
  # on pages throughout the dashboard.
  ATTRIBUTE_TYPES = {
    notices: Field::HasMany,
    authorizations: Field::HasMany,
    passkeys: Field::HasMany,
    bulk_uploads: Field::HasMany,
    id: Field::Number.with_options(searchable: true),
    email: Field::String,
    nickname: Field::String,
    created_at: Field::DateTime,
    updated_at: Field::DateTime,
    token: Field::String,
    last_login: Field::DateTime,
    validation_date: Field::DateTime,
    access: Field::Enum.with_options(searchable: false),
    flags: Field::Number,
    analyzer: Field::Enum.with_options(searchable: false),
    name: Field::String,
    street: Field::String,
    zip: Field::String,
    city: Field::String,
    appendix: Field::String,
    latitude: Field::Number.with_options(decimals: 2),
    longitude: Field::Number.with_options(decimals: 2),
  }.freeze

  # COLLECTION_ATTRIBUTES
  # an array of attributes that will be displayed on the model's index page.
  #
  # By default, it's limited to four items to reduce clutter on index pages.
  # Feel free to add, remove, or rearrange items.
  COLLECTION_ATTRIBUTES = [
    :id,
    :created_at,
    :last_login,
    :nickname,
    :name,
    :email,
    :access,
  ].freeze

  # SHOW_PAGE_ATTRIBUTES
  # an array of attributes that will be displayed on the model's show page.
  SHOW_PAGE_ATTRIBUTES = [
    :id,
    :email,
    :nickname,
    :created_at,
    :updated_at,
    :token,
    :last_login,
    :validation_date,
    :access,
    :analyzer,
    :flags,
    :name,
    :street,
    :zip,
    :city,
    :appendix,
    :latitude,
    :longitude,
    :notices,
    :authorizations,
    :passkeys,
    :bulk_uploads,
  ].freeze

  # FORM_ATTRIBUTES
  # an array of attributes that will be displayed
  # on the model's form (`new` and `edit`) pages.
  FORM_ATTRIBUTES = [
    :email,
    :nickname,
    :token,
    :last_login,
    :validation_date,
    :access,
    :analyzer,
    :flags,
    :name,
    :street,
    :zip,
    :city,
    :appendix,
  ].freeze

  # Overwrite this method to customize how users are displayed
  # across all pages of the admin dashboard.
  #
  def display_resource(user)
    user.nickname
  end
end
