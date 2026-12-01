# frozen_string_literal: true

require "numo/narray"
require "onnxruntime"

# Finds license plates in a photo and reads them locally with two small ONNX
# models (YOLOv9 plate detector from open-image-models and the CCT plate OCR
# from fast-plate-ocr, both MIT licensed), picks the plate of the vehicle the
# photos are about and cuts a full-resolution crop of that vehicle for the vision model.
class PlateReader
  MODEL_DIR = Rails.root.join("vendor/plate_models")
  MODELS = {
    detector: {
      url: "https://github.com/ankandrew/open-image-models/releases/download/assets/yolo-v9-t-640-license-plates-end2end.onnx",
      sha256: "c3c1026ca7d0585dd88084d68182dd897113712fa734ae1557ca70174440c076",
      path: MODEL_DIR.join("yolo-v9-t-640-license-plates-end2end.onnx"),
    },
    ocr: {
      url: "https://github.com/ankandrew/cnn-ocr-lp/releases/download/arg-plates/cct_s_v2_global.onnx",
      sha256: "384bbbd2cea3ef54761d3df70822ef3a349ee1a112aeafddbe0e3ba06bc6e47b",
      path: MODEL_DIR.join("cct_s_v2_global.onnx"),
    },
  }.freeze

  DETECTOR_SIZE = 640
  DETECTOR_THRESHOLD = 0.4
  OCR_ALPHABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_"
  OCR_WIDTH = 128
  OCR_HEIGHT = 64
  # A plate seen in more photos wins; otherwise the best layout score must beat
  # the runner-up by this factor, or the choice is ambiguous.
  AMBIGUITY_RATIO = 2.0
  # Local OCR readings within this edit distance count as the same plate.
  SAME_PLATE_DISTANCE = 2

  Plate = Data.define(:photo, :box, :confidence, :text, :area, :center_distance) do
    # Offenders are photographed large and centered.
    def score
      Math.sqrt(area) * (1 - center_distance) * [confidence / 0.5, 1].min
    end
  end

  Subject = Data.define(:plate, :ambiguous, :candidates)

  def self.available?
    MODELS.each_value.all? { |model| model[:path].exist? }
  end

  def self.same_plate?(text, other)
    text = compact(text)
    text.length >= 4 && DidYouMean::Levenshtein.distance(text, compact(other)) <= SAME_PLATE_DISTANCE
  end

  def self.compact(text)
    text.to_s.upcase.gsub(/[^A-Z0-9ÄÖÜ]/, "")
  end

  def self.model(name)
    @models ||= {}
    @models[name] ||= OnnxRuntime::Model.new(MODELS.fetch(name)[:path].to_s)
  end

  # All plates in an image file, with boxes in auto-oriented pixel coordinates.
  def detect(path, photo: nil)
    width, height = dimensions(path)
    boxes = detect_boxes(path, width, height)
    texts = read_texts(path, boxes.map(&:first))
    boxes.zip(texts).map do |(box, confidence), text|
      x1, y1, x2, y2 = box
      Plate.new(
        photo:,
        box:,
        confidence:,
        text:,
        area: (x2 - x1) * (y2 - y1).fdiv(width * height),
        center_distance: Math.hypot((x1 + x2) / 2.0 / width - 0.5, (y1 + y2) / 2.0 / height - 0.5),
      )
    end
  end

  # Groups plates across photos by their local reading. Returns the best plate of
  # the winning group, whether that choice is ambiguous, and the best plate of
  # every group ordered by preference.
  def choose_subject(plates)
    groups = []
    plates.each do |plate|
      group = groups.find { |g| self.class.same_plate?(plate.text, g[:text]) }
      group ||= { text: plate.text, plates: [] }.tap { |g| groups << g }
      group[:plates] << plate
    end
    return if groups.empty?

    ranked = groups.map do |group|
      best = group[:plates].max_by(&:score)
      photos = group[:plates].map(&:photo).uniq.size
      { best:, photos:, rank: photos + best.score }
    end
    ranked.sort_by! { |group| -group[:rank] }

    top, second = ranked
    ambiguous = second.present? && top[:photos] == second[:photos] &&
                top[:best].score < second[:best].score * AMBIGUITY_RATIO
    Subject.new(plate: top[:best], ambiguous:, candidates: ranked.pluck(:best))
  end

  # The plate and the car body around it, for reading plate, brand and color in one
  # request: 1.5 plate widths left and right, 2 above, half a plate width below.
  def vehicle_jpeg(path, box)
    width, height = dimensions(path)
    x1, y1, x2, y2 = box
    plate_width = x2 - x1
    left = [x1 - (1.5 * plate_width).to_i, 0].max
    top = [y1 - (2 * plate_width), 0].max
    crop_width = [x2 + (1.5 * plate_width).to_i, width].min - left
    crop_height = [y2 + (plate_width / 2), height].min - top
    convert_binary do |convert|
      convert << "#{path}[0]"
      convert.auto_orient
      convert.crop "#{crop_width}x#{crop_height}+#{left}+#{top}"
      convert.repage.+
      convert.quality 90
      convert << "JPEG:-"
    end
  end

  private

  # MiniMagick strips a trailing newline from stdout, which corrupts raw pixel
  # data that happens to end in 0x0A; its block form yields the output untouched.
  def convert_binary
    tool = MiniMagick.convert
    yield tool
    output = nil
    tool.call { |stdout, _stderr, _status| output = stdout }
    output
  end

  # Width and height after EXIF orientation, read from the header only.
  def dimensions(path)
    width, height, orientation = MiniMagick.identify do |identify|
      identify.ping
      identify.format "%w %h %[orientation]"
      identify << "#{path}[0]"
    end.split
    width = width.to_i
    height = height.to_i
    orientation.start_with?("Left", "Right") ? [height, width] : [width, height]
  end

  def detect_boxes(path, width, height)
    ratio = [DETECTOR_SIZE.fdiv(height), DETECTOR_SIZE.fdiv(width)].min
    resized_width = (width * ratio).round
    resized_height = (height * ratio).round
    pad_x = (DETECTOR_SIZE - resized_width) / 2.0
    pad_y = (DETECTOR_SIZE - resized_height) / 2.0

    # Letterboxed, planar RGB scaled to 0..1, as the YOLOv9 export expects.
    pixels = convert_binary do |convert|
      convert.define "jpeg:size=#{DETECTOR_SIZE * 2}x#{DETECTOR_SIZE * 2}"
      convert << "#{path}[0]"
      convert.auto_orient
      convert.filter "Triangle"
      convert.resize "#{resized_width}x#{resized_height}!"
      convert.background "rgb(114,114,114)"
      convert.gravity "center"
      convert.extent "#{DETECTOR_SIZE}x#{DETECTOR_SIZE}"
      convert.interlace "plane"
      convert.depth 32
      convert.define "quantum:format=floating-point"
      convert << "RGB:-"
    end
    input = Numo::SFloat.from_binary(pixels).reshape(1, 3, DETECTOR_SIZE, DETECTOR_SIZE)

    # Each row: batch index, x1, y1, x2, y2, class, score in letterboxed coordinates.
    self.class.model(:detector).predict({ "images" => input })["output0"].filter_map do |row|
      score = row[6]
      next if score < DETECTOR_THRESHOLD

      x1, y1, x2, y2 = row[1, 4]
      box = [
        ((x1 - pad_x) / ratio).to_i.clamp(0, width),
        ((y1 - pad_y) / ratio).to_i.clamp(0, height),
        ((x2 - pad_x) / ratio).to_i.clamp(0, width),
        ((y2 - pad_y) / ratio).to_i.clamp(0, height),
      ]
      [box, score] if box[2] > box[0] && box[3] > box[1]
    end
  end

  # Local OCR of each box, from a single full-resolution decode.
  def read_texts(path, boxes)
    return [] if boxes.empty?

    pixels = convert_binary do |convert|
      convert << "#{path}[0]"
      convert.auto_orient
      convert.filter "Triangle"
      boxes.each do |x1, y1, x2, y2|
        convert.stack do |crop|
          crop.clone "0"
          crop.crop "#{x2 - x1}x#{y2 - y1}+#{x1}+#{y1}"
          crop.repage.+
          crop.resize "#{OCR_WIDTH}x#{OCR_HEIGHT}!"
        end
      end
      convert.delete "0"
      convert.depth 8
      convert << "RGB:-"
    end
    input = Numo::UInt8.from_binary(pixels).reshape(boxes.size, OCR_HEIGHT, OCR_WIDTH, 3)

    self.class.model(:ocr).predict({ "input" => input })["plate"].map do |slots|
      slots.map { |probabilities| OCR_ALPHABET[probabilities.each_with_index.max[1]] }.join.sub(/_+\z/, "")
    end
  end
end
