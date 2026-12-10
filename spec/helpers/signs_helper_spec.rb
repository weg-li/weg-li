# frozen_string_literal: true

require "spec_helper"

describe SignsHelper do
  context "chargify" do
    it "returns an array of signs" do
      Fabricate.create(:charge, tbnr: "123456", description: "blubbi Falschperker 314")
      expect(helper.chargify(nil)).to eql([])
      expect(helper.chargify("314")).to eql([["123456", "blubbi Falschperker 314"]])
    end
  end

  context "significant" do
    it "returns an array of signs" do
      Fabricate.create(:sign, number: "000", description: "bla")
      Fabricate.create(:sign, number: "000.1", description: "bla")

      expect(helper.significant(nil)).to eql(nil)
      expect(helper.significant("hi")).to eql([])
      expect(helper.significant("hi 000")).to eql([Sign.find_by(number: "000")])
    end
  end

  context "signify" do
    it "adds style to show signs" do
      Fabricate.create(:sign, number: "000", description: "bla")
      Fabricate.create(:sign, number: "000.1", description: "bla")
      Fabricate.create(:sign, number: "000-1", description: "bla")
      Fabricate.create(:sign, number: "000.1-10", description: "bla")
      Fabricate.create(:sign, number: "456", description: "bla")

      expect(helper.signify(nil)).to eql(nil)
      expect(helper.signify("hi")).to eql("hi")
      expect(helper.signify("hi 000")).to eql("hi <a class=\"sign\" href=\"/signs/000\">000</a>")
      expect(helper.signify("hi 000.1")).to eql("hi <a class=\"sign\" href=\"/signs/000.1\">000.1</a>")
      expect(helper.signify("hi 000-1")).to eql("hi <a class=\"sign\" href=\"/signs/000-1\">000-1</a>")
      expect(helper.signify("hi 000.1-10")).to eql("hi <a class=\"sign\" href=\"/signs/000.1-10\">000.1-10</a>")
      expect(helper.signify("hi <000/456>")).to eql("hi &lt;<a class=\"sign\" href=\"/signs/000\">000</a>/<a class=\"sign\" href=\"/signs/456\">456</a>&gt;")
    end
  end
end
