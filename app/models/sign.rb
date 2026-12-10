# frozen_string_literal: true

class Sign < ApplicationRecord
  validates :number, :description, presence: true
  validates :number, uniqueness: true

  acts_as_api

  api_accessible :public_beta do |template|
    %i[
      number
      description
      url
      created_at
      updated_at
    ].each { |key| template.add(key) }
  end

  scope(:ordered, -> { order(number: :asc) })
  scope(:search, ->(term) { where("number ILIKE :term OR description ILIKE :term", term: "%#{term}%") })

  def grouped?
    number =~ /-/
  end

  def category?
    return false if grouped?

    !file.exist?
  end

  def parent_number
    return nil if category?

    number.split("-")[0]
  end

  def parent
    return nil if category?

    @parent ||= self.class.from_param(parent_number)
  end

  def children
    return [] unless category?

    @children ||= self.class.where("number LIKE ?", "#{number}-%")
  end

  def image
    "signs/#{number}.png"
  end

  def url
    Rails.application.routes.url_helpers.root_url(Rails.configuration.action_mailer.default_url_options) + image
  end

  def file
    Rails.root.join("public", image)
  end

  ID_REGEX = %r{([\d-]+\.?[\d-]*\d)-?([^.^/]*)}

  def self.from_param(param)
    if param =~ ID_REGEX
      param = $1
    end
    find_by!(number: param)
  end

  def to_param
    "#{number}-#{description.parameterize}"
  end
end
