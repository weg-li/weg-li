# frozen_string_literal: true

# Redacts a notice's photos in place. The photo attachment is pointed at a redacted
# copy, so mails, PDFs, exports and public pages only ever see that, while keyed
# analysis data stays attached. The original blob is kept privately as one of the
# notice's original_photos and can be restored.
class NoticeRedactor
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
    source = original(photo)&.blob || photo.blob
    redactor = PhotoRedactor.new
    jpeg, regions = source.open do |file|
      regions = redactor.regions(file.path, keep: offender_plates)
      [redactor.apply(file.path, regions, mode), regions]
    end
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

  # Plates that stay readable: the registration on the notice and the offender's
  # plate as read locally. Without either, PhotoRedactor leaves all plates alone.
  def offender_plates
    [@notice.registration, @notice.data_sets.vehicle_crop.first&.data&.dig("local_ocr")].compact_blank
  end
end
