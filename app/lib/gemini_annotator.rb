# frozen_string_literal: true

class GeminiAnnotator
  attr_accessor :model

  def initialize(model: nil)
    @model = model || ENV.fetch("GEMINI_MODEL", "gemini-2.5-flash-lite")
  end

  def annotate_object(uri)
    normalize_vehicles(call_api(request_body_with_uri(uri)))
  end

  def annotate_file(file_name = Rails.root.join("spec/fixtures/files/mercedes.jpg").to_s)
    image_bytes = File.binread(file_name)
    encoded = Base64.strict_encode64(image_bytes)
    normalize_vehicles(call_api(request_body_with_inline_data(encoded)))
  end

  # Reads plate, brand and color from a JPEG crop around the vehicle's plate.
  def read_vehicle(jpeg)
    encoded = Base64.strict_encode64(jpeg)
    result = call_api(request_body_with_inline_data(encoded, prompt: vehicle_prompt, schema: vehicle_schema))
    result["registration"] = Vehicle.registration(result["registration"], country: result["country"]) if result
    result
  end

  private

  def call_api(json)
    response = client.post(api_url, json: json, headers: { "x-goog-api-key": api_key, "Content-Type": "application/json" })

    if response.status.success?
      parse_response(response)
    else
      raise HTTP::ResponseError.new, "Request failed with status #{response.status}: #{response.body}"
    end
  end

  def request_body_with_uri(gcs_uri, mime_type: "image/jpeg")
    {
      contents: [{
        parts: [
          { file_data: { mime_type:, file_uri: gcs_uri } },
          { text: prompt },
        ],
      }],
      service_tier: "standard",
      generationConfig: generation_config,
    }
  end

  def request_body_with_inline_data(encoded_image, mime_type: "image/jpeg", prompt: self.prompt, schema: response_schema)
    {
      contents: [{
        parts: [
          { inline_data: { mime_type:, data: encoded_image } },
          { text: prompt },
        ],
      }],
      service_tier: "standard",
      generationConfig: generation_config(schema),
    }
  end

  def generation_config(schema = response_schema)
    {
      responseMimeType: "application/json",
      responseSchema: schema,
    }
  end

  def prompt
    <<~PROMPT
      You are a license plate OCR specialist analyzing a photo from Germany.

      IMPORTANT:
      - Only transcribe characters you can clearly read
      - Ignore TÜV/HU stickers (colored round seals) - they are NOT letters
      - If uncertain about any character, return null for the whole plate
      - Do NOT guess or hallucinate characters

      ## German License Plate Format for KFZ (cars, trucks, bikes, vans, buses, trailers)

      Format: [DISTRICT] [LETTERS] [NUMBERS]
      - DISTRICT: 1-3 letters (city code like B, M, HH, KÜN)
      - LETTERS: 1-2 letters
      - NUMBERS: 1-4 digits
      - Optional E/H suffix for electric/historic

      Examples: "B AB 1234", "M XY 567", "HH A 1", "KÜN AB 12"

      ## German License Plate Format for Versicherungskennzeichen (mopeds, e-scooters, e-bikes)

      Format: 3[LETTERS] 3[NUMBERS]

      Examples: "780 HGA", "498 ABC"

      ## Foreign License Plate Format for KFZ

      Examples: Polish "SK 4C 001", Italian "MI AB 12345", French "AB-123-CD"

      ## Task

      For each vehicle, extract:
      - registration: License plate text. Use SPACE between district, letters, and numbers. Set to null if not clearly readable.
      - brand: Manufacturer name (e.g. "Mercedes-Benz", "BMW", "Volkswagen"). Set to null if not identifiable.
      - color: Body color. Must be one of: #{Vehicle.colors.join(', ')}. Set to null if not determinable.
      - vehicle_type: Must be one of: #{Brand.kinds.keys.join(', ')}.
      - is_likely_subject: true if this vehicle is likely the main subject of the photo.
      - country_code: ISO 3166-1 alpha-2 code of the issuing country if it's a foreign plate (e.g. "FR" for France, "PL" for Poland), null if it's a German plate or not identifiable.

      Return a JSON object with:
      - vehicles: Array of all vehicles, ordered by likelihood of being the main subject (most likely first).
    PROMPT
  end

  def vehicle_prompt
    <<~PROMPT
      This image shows a vehicle around its license plate, photographed in Germany.
      Read the plate exactly as printed and identify the vehicle.

      For German plates, write area code, letters and digits separated by single spaces,
      plus an optional E or H suffix without space, e.g. "B X 2046", "M AB 123E", "HH ZY 7H".
      The area code is separated from the letters by the round registration and inspection
      seals; those seals are not characters. For other countries, write the plate as
      printed with its own spacing. If you cannot read it with confidence, set readable to false
      and give your best guess.

      Return registration, country (ISO code, D for Germany), readable,
      brand (manufacturer, e.g. "Mercedes-Benz", "BMW", "Volkswagen", null if not identifiable)
      and color (body color, one of: #{Vehicle.colors.join(', ')}, null if not determinable).
    PROMPT
  end

  def vehicle_schema
    {
      type: "OBJECT",
      properties: {
        registration: { type: "STRING", nullable: true },
        country: { type: "STRING", nullable: true },
        readable: { type: "BOOLEAN" },
        brand: { type: "STRING", nullable: true },
        color: { type: "STRING", nullable: true, enum: Vehicle.colors },
      },
      required: %w[registration country readable brand color],
    }
  end

  def response_schema
    {
      type: "OBJECT",
      properties: {
        vehicles: {
          type: "ARRAY",
          items: {
            type: "OBJECT",
            properties: {
              registration: { type: "STRING", nullable: true },
              brand: { type: "STRING", nullable: true },
              color: { type: "STRING", nullable: true, enum: Vehicle.colors },
              vehicle_type: { type: "STRING", nullable: true, enum: Brand.kinds.keys },
              is_likely_subject: { type: "BOOLEAN" },
              country_code: { type: "STRING", nullable: true },
            },
            required: %w[registration brand color vehicle_type is_likely_subject country_code],
          },
        },
      },
      required: %w[vehicles],
    }
  end

  def parse_response(response)
    body = response.body.to_s
    data = JSON.parse(body)
    text = data.dig("candidates", 0, "content", "parts", 0, "text")
    return nil if text.blank?

    result = JSON.parse(text)
    result["model_version"] = model
    result
  rescue JSON::ParserError => e
    raise HTTP::ResponseError.new, "Response malformed: #{e.message} (#{response.body})"
  end

  def normalize_vehicles(result)
    Array(result&.dig("vehicles")).each do |vehicle|
      vehicle["registration"] = Vehicle.registration(vehicle["registration"], country: vehicle["country_code"])
    end
    result
  end

  def client
    @client ||= HTTP.use(logging: { logger: Rails.logger }).timeout(timeout)
  end

  def api_url
    "#{endpoint}/v1beta/models/#{model}:generateContent"
  end

  def endpoint
    "https://generativelanguage.googleapis.com"
  end

  def api_key
    ENV.fetch("GEMINI_API_KEY")
  end

  def timeout
    ENV.fetch("GEMINI_TIMEOUT_SECONDS", "30").to_i
  end
end
