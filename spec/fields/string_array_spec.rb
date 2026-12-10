# frozen_string_literal: true

require "spec_helper"

describe Administrate::Field::StringArray do
  it "formats array values as comma-separated text" do
    field = described_class.new(:aliases, ["first@example.com", "second@example.com"], :show)

    expect(field.to_s).to eql("first@example.com, second@example.com")
  end
end
