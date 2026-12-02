# frozen_string_literal: true

class AnalyzerJob < ApplicationJob
  include ActiveJob::Continuable
  include PhotoHelper
  include Rails.application.routes.url_helpers

  retry_on EXIFR::MalformedJPEG, attempts: 5, wait: :polynomially_longer
  retry_on ActiveStorage::FileNotFoundError, attempts: 5, wait: :polynomially_longer
  retry_on Errno::ECONNRESET, attempts: 5, wait: :polynomially_longer

  discard_on Encoding::UndefinedConversionError
  discard_on ActiveRecord::RecordInvalid

  def perform(notice, blueprint = nil)
    @notice = notice
    @blueprint = blueprint
    step :handle_exif
    step :handle_gemini
    step :handle_redaction
    step :finalize
  end

  private

  def handle_exif
    @notice.photos.each do |photo|
      uri = image_url(photo)
      exif = URI.open(uri) { |data| exifer.metadata(data) }
      next if exif.blank?

      exif_data_set = @notice.data_sets.create!(data: exif, kind: :exif, keyable: photo)

      # the last or first exif is the good as any other
      coords = exif_data_set.coords
      next if coords.blank?

      if @notice.data_sets.geocoder.blank?
        result = Geocoder.search(coords)
        if result.present?
          geocoder_data_set = @notice.data_sets.create!(data: result, kind: :geocoder, keyable: photo)
          if @notice.user.from_exif?
            address = geocoder_data_set.address
            @notice.latitude = address[:latitude]
            @notice.longitude = address[:longitude]
            @notice.zip = address[:zip]
            @notice.city = address[:city]
            @notice.street = address[:street]
          end
        end
      end

      if @notice.data_sets.proximity.blank?
        result = Notice.nearest_tbnrs(coords.first, coords.last, @notice.user.id)
        if result.present?
          proximity_data_set = @notice.data_sets.create!(data: result, kind: :proximity, keyable: photo)
          if @notice.user.from_proximity?
            @notice.tbnr ||= proximity_data_set.tbnrs.first
          end
        end
      end
    end

    if @notice.user.from_exif?
      dates = @notice.dates_from_photos
      @notice.start_date ||= dates.first
      @notice.end_date ||= dates.last
    end
  ensure
    @notice.save_incomplete!
  end

  # Reads plate, brand and color from a full-resolution crop around the offender's
  # plate, found by the vision service. Whole photos are only sent to the model when
  # no plate is found, to decide between two equally likely vehicles, or when the
  # service is not configured or unavailable.
  def handle_gemini
    return if @notice.user.no_analyzer?
    return annotate_photos unless VisionClient.configured?

    analysis = vision_client.analyze(@notice.photos.to_a)
    candidates = analysis["candidates"]
    return annotate_photos if candidates.empty?

    candidate = candidates.first
    if analysis["ambiguous"] && (registration = annotate_photos(apply: false))
      candidate = candidates.find { |c| Vehicle.same_plate?(c["text"], registration) } || candidate
    end

    result = gemini_annotator(@notice.user.analyzer).read_vehicle(Base64.decode64(candidate["crop"]))
    return if result.blank?

    data = result.merge("local_ocr" => candidate["text"], "box" => candidate["box"], "ambiguous" => analysis["ambiguous"])
    data_set = @notice.data_sets.create!(data:, kind: :vehicle_crop, keyable: candidate["photo"])
    apply_registrations(@notice, data_set.registrations, data_set) if data_set.registrations.present?
  rescue VisionClient::Error
    Appsignal.increment_counter("analyzer_job.vision_error", 1)
    annotate_photos if @notice.data_sets.gemini.none?
  rescue HTTP::TimeoutError
    Appsignal.increment_counter("analyzer_job.timeout", 1, model: @notice.user.analyzer)
  rescue HTTP::ResponseError
    Appsignal.increment_counter("analyzer_job.response_error", 1, model: @notice.user.analyzer)
  ensure
    @notice.save_incomplete!
  end

  # Hides bystanders' plates and faces if the user asked for it in their settings.
  def handle_redaction
    return if @notice.user.photo_redaction_manual? || !PhotoRedactor.available?

    redactor = NoticeRedactor.new(@notice)
    @notice.photos.each { |photo| redactor.redact(photo, @notice.user.photo_redaction) }
  rescue MiniMagick::Error, OnnxRuntime::Error
    Appsignal.increment_counter("analyzer_job.redaction_error", 1)
  end

  # Sends whole photos until one shows a readable plate; returns that registration.
  def annotate_photos(apply: true)
    gemini_model = @notice.user.analyzer

    @notice.photos.each do |photo|
      uri = image_url(photo)
      result = gemini_annotator(gemini_model).annotate_object(uri)
      next if result.blank?

      data_set = @notice.data_sets.create!(data: result, kind: :gemini, keyable: photo)

      registrations = data_set.registrations
      if registrations.present?
        apply_registrations(@notice, registrations, data_set) if apply
        return registrations.first
      end
    end
    nil
  rescue HTTP::TimeoutError
    Appsignal.increment_counter("analyzer_job.timeout", 1, model: gemini_model)
    nil
  rescue HTTP::ResponseError
    Appsignal.increment_counter("analyzer_job.response_error", 1, model: gemini_model)
    nil
  end

  def finalize
    @notice.status = :open
    @notice.apply_blueprint
    @notice.save_incomplete!
  end

  def apply_registrations(notice, registrations, data_set)
    notice.apply_favorites(registrations) if notice.user.from_history?

    if notice.user.from_recognition?
      notice.registration ||= registrations.first
      notice.brand ||= data_set.brands.first
      notice.color ||= data_set.colors.first
    end
  end

  def vision_client
    @vision_client ||= VisionClient.new
  end

  def gemini_annotator(model = nil)
    GeminiAnnotator.new(model: model)
  end

  def image_url(photo)
    if Rails.env.development?
      photo.url
    else
      cloudflare_image_resize_url(photo.key, :default, true)
    end
  end

  def exifer
    @exifer ||= ExifAnalyzer.new
  end
end
