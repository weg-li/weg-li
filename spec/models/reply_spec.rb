# frozen_string_literal: true

require "spec_helper"

describe Reply do
  let(:reply) { Fabricate.build(:reply) }

  context "validation" do
    it "is valid" do
      expect(reply).to be_valid
    end
  end

  context "active" do
    it "only includes replies whose notice is not archived" do
      active_reply = Fabricate(:reply, notice: Fabricate(:notice, archived: false))
      Fabricate(:reply, notice: Fabricate(:notice, archived: true))

      expect(described_class.active).to contain_exactly(active_reply)
    end
  end
end
