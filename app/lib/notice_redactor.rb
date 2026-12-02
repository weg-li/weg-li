# frozen_string_literal: true

# Redacts a notice's photos in place. The photo attachment is pointed at a redacted
# copy, so mails, PDFs, exports and public pages only ever see that, while keyed
# analysis data stays attached. The original blob is kept privately as one of the
# notice's original_photos and can be restored.
class NoticeRedactor
  MODES = %w[blur mask].freeze

  def self.available?
    VisionClient.configured?
  end

  def initialize(notice)
    @notice = notice
  end

  def redacted?(photo)
    redaction(photo).present?
  end

  def original(photo)
    data_set = redaction(photo)
    @notice.original_photos.find_by(blob_id: data_set.data["original_blob_id"]) if data_set
  end

  def redact(photo, mode)
    raise ArgumentError, "Unknown redaction mode #{mode}" unless MODES.include?(mode)

    source = original(photo)&.blob || photo.blob
    regions = regions(source)
    jpeg = vision.redact(source, regions, mode)
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(jpeg), filename: photo.filename.to_s, content_type: "image/jpeg")

    previous = photo.blob
    ActiveRecord::Base.transaction do
      @notice.original_photos.attach(source) if previous == source
      photo.update!(blob:)
      data_set = @notice.data_sets.redaction.find_or_initialize_by(keyable: photo)
      data_set.update!(data: { "original_blob_id" => source.id, "mode" => mode, "regions" => regions })
    end
    previous.purge_later unless previous == source
  end

  def restore(photo)
    original = original(photo)
    return unless original

    redacted = photo.blob
    ActiveRecord::Base.transaction do
      photo.update!(blob: original.blob)
      # Only the extra attachment goes; the blob is the photo's again.
      original.delete
      redaction(photo).destroy!
    end
    redacted.purge_later
  end

  # Drops the private original along with a photo that is being deleted.
  def discard(photo)
    original(photo)&.purge_later
    redaction(photo)&.destroy!
  end

  private

  def redaction(photo)
    @notice.data_sets.redaction.find_by(keyable: photo)
  end

  # Every plate except the offender's, and every face. Without a known offender
  # plate, plates are left alone so it cannot be hidden by mistake.
  def regions(source)
    analysis = vision.analyze([source])
    keep = offender_plates
    plates = keep.empty? ? [] : analysis["plates"].reject { |plate| keep.any? { |text| Vehicle.same_plate?(plate["text"], text) } }
    (plates + analysis["faces"]).pluck("box")
  end

  def vision
    @vision ||= VisionClient.new
  end

  # Plates that stay readable: the registration on the notice and the offender's
  # plate as read by the vision service.
  def offender_plates
    [@notice.registration, @notice.data_sets.vehicle_crop.first&.data&.dig("local_ocr")].compact_blank
  end
end
