# frozen_string_literal: true

require "spec_helper"

describe PhotoRedactor do
  let(:photo) { file_fixture("mercedes.jpg").to_s }

  describe "#apply" do
    it "masks regions in black and keeps the photo's size" do
      jpeg = subject.apply(photo, [[100, 100, 300, 200]], "mask")

      image = MiniMagick::Image.read(jpeg)
      expect(image.dimensions).to eql([3000, 4000])
      expect(image.crop("100x50+150+120")["%[fx:maxima]"].to_f).to be < 0.05
    end

    it "blurs regions" do
      jpeg = subject.apply(photo, [[1739, 2375, 2270, 2565]], "blur")

      # A blurred plate has almost no fine contrast left.
      plate = MiniMagick::Image.read(jpeg).tap { |image| image.crop("531x190+1739+2375") }
      expect(plate["%[fx:standard_deviation]"].to_f).to be < MiniMagick::Image.open(photo).tap { |image| image.crop("531x190+1739+2375") }["%[fx:standard_deviation]"].to_f / 2
    end

    it "rejects unknown modes" do
      expect { subject.apply(photo, [], "paint") }.to raise_error(ArgumentError)
    end
  end

  context "with the ONNX models" do
    before { skip "run rake plates:download_models" unless PhotoRedactor.available? }

    it "hides plates other than the offender's" do
      expect(subject.regions(photo, keep: ["HH AB 123"])).to eql([[1659, 2346, 2350, 2594]])
      expect(subject.regions(photo, keep: ["RD WN 200"])).to be_empty
    end

    it "leaves plates alone without a known offender plate" do
      expect(subject.regions(photo)).to be_empty
    end
  end
end
