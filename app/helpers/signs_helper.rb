# frozen_string_literal: true

module SignsHelper
  SIGNS_REGEX = /(\d{3,4}(\.\d{1,2})?(-\d{1,2})?)/

  def chargify(number)
    Memo::It.memo do
      return [] if number.blank?

      Charge.tbnrs_with_description.select do |_tbnr, description|
        description.match(number)
      end
    end
  end

  def signify(text, link: true)
    Memo::It.memo do
      return text if text.blank?

      text = h(text)
      text.gsub(SIGNS_REGEX) do |match|
        sign = Sign.find_by(number: match)
        if sign.nil?
          match
        elsif !sign.file.exist?
          link_to_if(link, match, sign_path(match), class: "sign")
        else
          image = image_tag(sign.url, alt: sign.description, class: "inline-sign", title: sign.description)
          link_to_if(link, match, sign_path(match), title: sign.description, class: "sign") + image
        end
      end.html_safe
    end
  end

  def significant(text)
    Memo::It.memo do
      return text if text.blank?

      text.scan(SIGNS_REGEX).map { |match| Sign.find_by(number: match) }.compact
    end
  end
end
