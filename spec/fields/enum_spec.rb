# frozen_string_literal: true

require "spec_helper"

describe Administrate::Field::Enum do
  let(:user) { User.new }

  it "provides enum choices for the dropdown" do
    field = described_class.new(:access, "admin", :form, resource: user)

    expect(field.selectable_options).to include(%w[Admin admin])
    expect(field.selectable_options.map(&:last)).to eql(User.accesses.keys)
  end

  it "formats enum values for display" do
    field = described_class.new(:access, "admin", :show, resource: user)

    expect(field.to_s).to eql("Admin")
  end
end
