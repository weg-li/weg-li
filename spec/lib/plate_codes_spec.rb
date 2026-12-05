# frozen_string_literal: true

require "spec_helper"

describe PlateCodes do
  describe ".parse" do
    it "reads codes and names from both columns of the KBA list" do
      codes = PlateCodes.parse(file_fixture("kba_plate_codes.txt").read)

      expect(codes).to eql(
        "A" => "Augsburg", "BAD" => "Baden-Baden, Stadt", "AA" => "Ostalbkreis", "BAR" => "Barnim",
        "WE" => "Weimar, Stadt", "TG" => "Nordsachsen", "TIR" => "Tirschenreuth",
        "TET" => "Rostock, Landkreis", "WDA" => "Zwickau"
      )
    end
  end

  describe ".insert" do
    let(:json) { %({\n  "A": "Augsburg",\n  "AÖ": "Altötting",\n  "B": "Berlin",\n  "ZW": "Zweibrücken [Stadt]"\n}) }

    it "adds entries in order and keeps existing lines untouched" do
      result = PlateCodes.insert(json, { "AP" => "Weimarer Land", "AB" => "Aschaffenburg", "ZZ" => "Burgenlandkreis" })

      expect(result).to eql(%({\n  "A": "Augsburg",\n  "AB": "Aschaffenburg",\n  "AÖ": "Altötting",\n  "AP": "Weimarer Land",\n  "B": "Berlin",\n  "ZW": "Zweibrücken [Stadt]",\n  "ZZ": "Burgenlandkreis"\n}))
      expect(JSON.parse(result).size).to be(7)
    end
  end
end
