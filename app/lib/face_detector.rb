# frozen_string_literal: true

require "numo/narray"
require "onnxruntime"

# Finds faces with YuNet (OpenCV Zoo, MIT licensed), for blurring bystanders.
# Boxes are [x1, y1, x2, y2] in auto-oriented pixel coordinates.
class FaceDetector
  MODELS = {
    face_detector: {
      url: "https://media.githubusercontent.com/media/opencv/opencv_zoo/main/models/face_detection_yunet/face_detection_yunet_2026may.onnx",
      sha256: "ebafce4e3c118d6554634be5c27ab333b4c047a9a8c3faf1d7cf93101c22f0f0",
      path: PlateReader::MODEL_DIR.join("face_detection_yunet_2026may.onnx"),
    },
  }.freeze

  # YuNet finds faces of about 10 to 300 pixels, so photos are searched at two
  # sizes to cover both close-ups and distant passers-by.
  SIZES = [640, 1600].freeze
  STRIDES = [8, 16, 32].freeze
  # Lower than YuNet's usual 0.9: hiding a poster face is cheaper than missing a person.
  THRESHOLD = 0.6
  NMS_OVERLAP = 0.3

  def self.available?
    MODELS.each_value.all? { |model| model[:path].exist? }
  end

  def self.model
    @model ||= OnnxRuntime::Model.new(MODELS[:face_detector][:path].to_s)
  end

  def detect(path)
    width, height = ImageFile.dimensions(path)
    faces = SIZES.flat_map { |size| detect_at(path, width, height, size) }
    suppress(faces).map(&:first)
  end

  private

  def detect_at(path, width, height, size)
    scale = [size.fdiv([width, height].max), 1.0].min
    resized_width = (width * scale).round
    resized_height = (height * scale).round
    # The network needs sides divisible by 32; pad right and bottom.
    input_width = (resized_width / 32.0).ceil * 32
    input_height = (resized_height / 32.0).ceil * 32

    pixels = ImageFile.convert_binary do |convert|
      convert.define "jpeg:size=#{resized_width}x#{resized_height}"
      convert << "#{path}[0]"
      convert.auto_orient
      convert.resize "#{resized_width}x#{resized_height}!"
      convert.background "black"
      convert.gravity "NorthWest"
      convert.extent "#{input_width}x#{input_height}"
      convert.interlace "plane"
      convert.depth 32
      convert.define "quantum:format=floating-point"
      convert << "RGB:-"
    end
    # YuNet takes BGR planes with values 0..255.
    rgb = Numo::SFloat.from_binary(pixels).reshape(3, input_height, input_width)
    input = (rgb[[2, 1, 0], true, true] * 255).reshape(1, 3, input_height, input_width)

    outputs = self.class.model.predict({ "input" => input }, output_type: :numo)
    STRIDES.flat_map do |stride|
      decode(outputs, stride, input_width / stride).map do |(x1, y1, x2, y2), score|
        [[x1, y1, x2, y2].map { |value| (value / scale).round }.then { |box| clamp(box, width, height) }, score]
      end
    end
  end

  # Same decoding as OpenCV's FaceDetectorYN: per grid cell, offsets from the cell
  # for the center and log-scale width and height, all in stride units.
  def decode(outputs, stride, columns)
    scores = Numo::NMath.sqrt(outputs["cls_#{stride}"].clip(0, 1) * outputs["obj_#{stride}"].clip(0, 1)).flatten
    boxes = outputs["bbox_#{stride}"].reshape(scores.size, 4)
    scores.ge(THRESHOLD).where.to_a.map do |index|
      row, column = index.divmod(columns)
      dx, dy, dw, dh = boxes[index, true].to_a
      center_x = (column + dx) * stride
      center_y = (row + dy) * stride
      face_width = Math.exp(dw) * stride
      face_height = Math.exp(dh) * stride
      [[center_x - (face_width / 2), center_y - (face_height / 2), center_x + (face_width / 2), center_y + (face_height / 2)], scores[index]]
    end
  end

  def clamp(box, width, height)
    x1, y1, x2, y2 = box
    [x1.clamp(0, width), y1.clamp(0, height), x2.clamp(0, width), y2.clamp(0, height)]
  end

  def suppress(faces)
    faces.sort_by { |_box, score| -score }.each_with_object([]) do |face, kept|
      kept << face if kept.none? { |other| overlap(face.first, other.first) > NMS_OVERLAP }
    end
  end

  def overlap(box, other)
    width = [[box[2], other[2]].min - [box[0], other[0]].max, 0].max
    height = [[box[3], other[3]].min - [box[1], other[1]].max, 0].max
    intersection = width * height
    union = ((box[2] - box[0]) * (box[3] - box[1])) + ((other[2] - other[0]) * (other[3] - other[1])) - intersection
    union.positive? ? intersection.fdiv(union) : 0
  end
end
