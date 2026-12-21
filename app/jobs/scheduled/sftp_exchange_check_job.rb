# frozen_string_literal: true

class Scheduled::SftpExchangeCheckJob < ApplicationJob
  def perform
    connector = SftpConnector.create("wuppertal")
    entries = connector.entries
    cutoff = 2.days.ago.to_date
    stale_directories = entries.filter_map do |name|
      date = Date.strptime(name, "%Y_%m_%d")
      name if date < cutoff
    rescue Date::Error
      nil
    end

    if stale_directories.empty?
      notify "SFTP exchange directory check OK: no folders older than 2 days."
    else
      notify "SFTP exchange directory contains folders older than 2 days: #{stale_directories.join(', ')}"
    end
  end
end
