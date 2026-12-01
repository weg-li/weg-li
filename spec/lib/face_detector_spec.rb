# frozen_string_literal: true

require "spec_helper"

describe FaceDetector do
  describe "decoding" do
    # One 640 x 640 pass: grids of 80, 40 and 20 cells for strides 8, 16 and 32.
    def outputs(stride:, cell:, score:, box:)
      { 8 => 6400, 16 => 1600, 32 => 400 }.to_h do |s, cells|
        cls = Numo::SFloat.zeros(1, cells, 1)
        obj = Numo::SFloat.zeros(1, cells, 1)
        bbox = Numo::SFloat.zeros(1, cells, 4)
        if s == stride
          cls[0, cell, 0] = score
          obj[0, cell, 0] = score
          bbox[0, cell, true] = box
        end
        [s, { "cls_#{s}" => cls, "obj_#{s}" => obj, "bbox_#{s}" => bbox }]
      end.values.reduce(:merge)
    end

    it "turns grid offsets into pixel boxes above the threshold" do
      # Cell 3 of row 2 at stride 16, centered half a cell in, 2 x 3 cells large.
      raw = outputs(stride: 16, cell: (2 * 40) + 3, score: 0.8, box: [0.5, 0.5, Math.log(2), Math.log(3)])

      faces = subject.send(:decode, raw, 16, 40)

      expect(faces.size).to eql(1)
      box, score = faces.first
      expect(box.map(&:round)).to eql([40, 16, 72, 64])
      expect(score).to be_within(0.001).of(0.8)
      expect(subject.send(:decode, outputs(stride: 16, cell: 5, score: 0.5, box: [0, 0, 0, 0]), 16, 40)).to be_empty
    end

    it "keeps the most confident of overlapping boxes" do
      faces = [[[0, 0, 100, 100], 0.7], [[5, 5, 105, 105], 0.9], [[300, 300, 340, 340], 0.65]]

      expect(subject.send(:suppress, faces)).to eql([[[5, 5, 105, 105], 0.9], [[300, 300, 340, 340], 0.65]])
    end
  end

  context "with the ONNX model" do
    before { skip "run rake plates:download_models" unless FaceDetector.available? }

    it "finds no faces on a photo of a car" do
      expect(subject.detect(file_fixture("mercedes.jpg").to_s)).to be_empty
    end
  end
end
