# frozen_string_literal: true

class NoticeMailer < ApplicationMailer
  include PhotoHelper

  def charge(notice, to: nil, send_via_pdf: false)
    @notice = notice
    @user = notice.user
    @district = notice.district
    @send_via_pdf = send_via_pdf

    forced_config = @district.forced_config(notice)

    if @district.winowig? || @district.owi21? || forced_config
      generator = ZipGenerator.new(@notice, forced_config || @district.config)
      data = generator.generate
      attachments[generator.filename] = data.read
    elsif send_via_pdf
      data = PdfGenerator.new.generate(@notice)
      attachments[notice.file_name] = data
    elsif @district.wuppertal?
      SftpJob.perform_later(notice)
    else
      @notice.photos.each do |photo|
        if @district.trier?
          photo_date = @notice.data_sets.exif.where(keyable: nil).take&.date_time || @notice.start_date
          text = photo_date.strftime("%d.%m.%Y %H:%M")
        end
        url = url_for_photo(photo, metadata: true, text: text)
        URI.open(url) { |file| attachments[photo.key] = file.read }
      end
    end

    subject = "Anzeige #{@notice.registration} / #{@notice.charge.description}"
    mail subject:,
         to: to || @district.email,
         cc: email_address_with_name(@user.email, @user.name),
         reply_to: email_address_with_name(@user.email, @user.name),
         from: email_address_with_name(@notice.wegli_email, @user.name)
  end

  def forward(notice, token)
    @notice = notice
    @user = notice.user
    @token = token

    subject = "Meldung übertragen: #{@notice.registration}"
    mail subject:, to: email_address_with_name(@user.email, @user.name)
  end
end
