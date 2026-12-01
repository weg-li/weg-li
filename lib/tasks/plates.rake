# frozen_string_literal: true

namespace :plates do
  desc "Download the plate, OCR and face models used by PlateReader and FaceDetector"
  # Runs during builds, where the app environment (database, secrets) may be missing.
  task :download_models do
    require "digest"
    require "open-uri"
    require Rails.root.join("app/lib/plate_reader").to_s
    require Rails.root.join("app/lib/face_detector").to_s

    PlateReader::MODELS.merge(FaceDetector::MODELS).each_value do |model|
      path = model[:path]
      next if path.exist? && Digest::SHA256.file(path).hexdigest == model[:sha256]

      path.dirname.mkpath
      data = URI.parse(model[:url]).open("rb", &:read)
      digest = Digest::SHA256.hexdigest(data)
      raise "Checksum mismatch for #{model[:url]}: #{digest}" unless digest == model[:sha256]

      path.binwrite(data)
      puts "Downloaded #{path.basename}"
    end
  end
end
