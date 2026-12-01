# frozen_string_literal: true

# Hides bystanders in evidence photos: every license plate except the offender's,
# and every face, either blurred or masked in black.
class PhotoRedactor
  MODES = %w[blur mask].freeze
  # Regions grow by this share of their size, so edges of plates and faces are covered too.
  MARGIN = 0.15

  def self.available?
    PlateReader.available? && FaceDetector.available?
  end

  # Boxes to hide, in auto-oriented pixel coordinates. keep lists readings of the
  # offender's plate; without any, plates are left alone so it cannot be hidden by mistake.
  def regions(path, keep: [])
    plates = keep.empty? ? [] : PlateReader.new.detect(path).reject { |plate| keep.any? { |text| PlateReader.same_plate?(plate.text, text) } }
    width, height = ImageFile.dimensions(path)
    (plates.map(&:box) + FaceDetector.new.detect(path)).map { |box| grow(box, width, height) }
  end

  # JPEG of the auto-oriented photo with the regions blurred or masked; EXIF is kept.
  def apply(path, regions, mode)
    raise ArgumentError, "Unknown redaction mode #{mode}" unless MODES.include?(mode)

    ImageFile.convert_binary do |convert|
      convert << "#{path}[0]"
      convert.auto_orient
      regions.each do |x1, y1, x2, y2|
        if mode == "mask"
          convert.fill "black"
          convert.draw "rectangle #{x1},#{y1} #{x2},#{y2}"
        else
          convert.region "#{x2 - x1}x#{y2 - y1}+#{x1}+#{y1}"
          # Strong enough that plates and faces cannot be recovered at this size.
          convert.blur "0x#{[[x2 - x1, y2 - y1].max / 6, 8].max}"
          convert.region.+
        end
      end
      convert.quality 92
      convert << "JPEG:-"
    end
  end

  private

  def grow(box, width, height)
    x1, y1, x2, y2 = box
    pad_x = ((x2 - x1) * MARGIN).round
    pad_y = ((y2 - y1) * MARGIN).round
    [[x1 - pad_x, 0].max, [y1 - pad_y, 0].max, [x2 + pad_x, width].min, [y2 + pad_y, height].min]
  end
end
