# frozen_string_literal: true

namespace :plates do
  desc "Add area codes from the KBA list that are missing in config/data/plates.json"
  # Runs in a scheduled GitHub Action, without a database.
  task :sync_codes do
    require "open-uri"
    require "open3"
    require Rails.root.join("app/lib/plate_codes").to_s

    pdf = URI.parse(PlateCodes::SOURCE).open("rb", &:read)
    text, status = Open3.capture2("pdftotext", "-layout", "-", "-", stdin_data: pdf, binmode: true)
    abort "pdftotext failed" unless status.success?

    codes = PlateCodes.parse(text.force_encoding(Encoding::UTF_8))
    # The list has well over 700 codes; far fewer means the PDF layout changed.
    abort "Parsed only #{codes.size} codes from the KBA list, check the parser" if codes.size < 700

    path = Rails.root.join("config/data/plates.json")
    missing = codes.except(*JSON.parse(path.read).keys)
    path.write(PlateCodes.insert(path.read, missing)) if missing.any?
    puts(missing.any? ? missing.map { |code, name| "#{code}: #{name}" } : "plates.json is up to date")
  end
end
