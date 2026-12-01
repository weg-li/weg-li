# frozen_string_literal: true

require "spec_helper"

describe PlateReader do
  def plate(text, photo: 1, area: 0.01, center_distance: 0.1, confidence: 0.9)
    PlateReader::Plate.new(photo:, box: [0, 0, 10, 10], confidence:, text:, area:, center_distance:)
  end

  describe "#choose_subject" do
    it "returns nil without plates" do
      expect(subject.choose_subject([])).to be_nil
    end

    it "prefers the plate seen in more photos over a larger one" do
      big = plate("BAB123", area: 0.05)
      repeated = [plate("HHXY42", photo: 1, area: 0.005), plate("HHXY4Z", photo: 2, area: 0.006)]

      result = subject.choose_subject([big, *repeated])

      expect(result.plate).to eql(repeated.last)
      expect(result.ambiguous).to be(false)
      expect(result.candidates).to eql([repeated.last, big])
    end

    it "picks the large, centered plate and flags close calls as ambiguous" do
      offender = plate("BAB123", area: 0.04, center_distance: 0.05)
      background = plate("MCD99", area: 0.002, center_distance: 0.4)
      expect(subject.choose_subject([background, offender])).to have_attributes(plate: offender, ambiguous: false)

      neighbor = plate("MCD99", area: 0.03, center_distance: 0.1)
      expect(subject.choose_subject([neighbor, offender])).to have_attributes(plate: offender, ambiguous: true)
    end
  end

  describe ".same_plate?" do
    it "matches readings within two edits and ignores spacing" do
      expect(PlateReader.same_plate?("B AB 123", "BAB128")).to be(true)
      expect(PlateReader.same_plate?("B AB 123", "HH XY 99")).to be(false)
      expect(PlateReader.same_plate?("B1", "B1")).to be(false)
    end
  end

  context "with the ONNX models" do
    before { skip "run rake plates:download_models" unless PlateReader.available? }

    let(:photo) { file_fixture("mercedes.jpg").to_s }

    it "detects and reads the plate" do
      plates = subject.detect(photo, photo: :mercedes)

      expect(plates.size).to eql(1)
      expect(plates.first).to have_attributes(photo: :mercedes, text: "RDWN200")
      expect(plates.first.box).to eql([1739, 2375, 2270, 2565])
    end

    it "cuts a JPEG crop of the vehicle around the plate" do
      jpeg = subject.vehicle_jpeg(photo, [1739, 2375, 2270, 2565])

      image = MiniMagick::Image.read(jpeg)
      expect(image.type).to eql("JPEG")
      expect(image.dimensions).to eql([2057, 1517])
    end
  end
end
