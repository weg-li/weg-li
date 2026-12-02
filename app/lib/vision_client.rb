# frozen_string_literal: true

# Client for the vision service in vision/, which finds plates and faces in photos
# and returns vehicle crops; it runs separately because the models need more memory
# than the workers have.
class VisionClient
  class Error < StandardError; end

  def self.configured?
    ENV["VISION_URL"].present? && ENV["VISION_TOKEN"].present?
  end

  # Plates, faces and vehicle crops for the photos (Active Storage attachments). Photo
  # indexes in the response are replaced by the attachments themselves.
  def analyze(photos)
    result = post("/analyze", photos: photos.map { |photo| { key: photo.key } }).parse
    %w[plates faces candidates].each do |list|
      result[list].each { |item| item["photo"] = photos[item["photo"]] }
    end
    result
  end

  # The photo as JPEG with the regions blurred or masked.
  def redact(photo, regions, mode)
    post("/redact", photo: { key: photo.key }, regions:, mode:).to_s
  end

  private

  def post(path, json)
    response = HTTP.auth("Bearer #{ENV.fetch('VISION_TOKEN')}").timeout(60).post("#{ENV.fetch('VISION_URL')}#{path}", json:)
    raise Error, "Vision service: #{response.status} #{response.body.to_s.first(200)}" unless response.status.success?

    response
  rescue HTTP::Error => e
    raise Error, "Vision service: #{e.message}"
  end
end
