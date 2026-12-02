# frozen_string_literal: true

require "spec_helper"

describe GeminiAnnotator do
  let(:api_key) { "test-gemini-api-key" }
  let(:model) { "gemini-flash-latest" }
  let(:api_url) { "https://generativelanguage.googleapis.com/v1beta/models/#{model}:generateContent" }

  before do
    ENV["GEMINI_API_KEY"] = api_key
    ENV["GEMINI_MODEL"] = model
  end

  let(:gemini_response) do
    {
      candidates: [{
        content: {
          parts: [{
            text: {
              vehicles: [
                {
                  registration: "HH AB 1234",
                  brand: "Mercedes-Benz",
                  color: "silver",
                  vehicle_type: "car",
                  is_likely_subject: true,
                },
                {
                  registration: "B XY 567",
                  brand: "BMW",
                  color: "black",
                  vehicle_type: "car",
                  is_likely_subject: false,
                },
              ],
            }.to_json,
          }],
        },
      }],
    }
  end

  after do
    ENV.delete("GEMINI_API_KEY")
    ENV.delete("GEMINI_MODEL")
  end

  describe "#annotate_file" do
    it "returns multi-vehicle structured data" do
      stub_request(:post, api_url)
        .to_return(
          status: 200,
          body: gemini_response.to_json,
          headers: { "Content-Type" => "application/json" },
        )

      result = subject.annotate_file

      expect(result["vehicles"].length).to eql(2)
      expect(result["vehicles"].first).to include(
        "registration" => "HH AB 1234",
        "brand" => "Mercedes-Benz",
        "color" => "silver",
        "is_likely_subject" => true,
      )
      expect(result["model_version"]).to eql(model)
    end

    it "normalizes plates in response" do
      response_with_bad_plate = {
        candidates: [{
          content: {
            parts: [{
              text: {
                vehicles: [{
                  registration: "B JJ188E",
                  brand: "Porsche",
                  color: "gray",
                  vehicle_type: "car",
                  is_likely_subject: true,
                }],
              }.to_json,
            }],
          },
        }],
      }

      stub_request(:post, api_url)
        .to_return(
          status: 200,
          body: response_with_bad_plate.to_json,
          headers: { "Content-Type" => "application/json" },
        )

      result = subject.annotate_file

      expect(result["vehicles"].first["registration"]).to eql("B JJ 188E")
    end

    it "keeps foreign plates as printed with their country" do
      vehicle = { registration: "CG 9121A", brand: "Opel", color: "gray", vehicle_type: "car", is_likely_subject: true, country_code: "PL" }
      body = { candidates: [{ content: { parts: [{ text: { vehicles: [vehicle] }.to_json }] } }] }
      stub_request(:post, api_url).to_return(status: 200, body: body.to_json, headers: { "Content-Type" => "application/json" })

      expect(subject.annotate_file["vehicles"].first["registration"]).to eql("(PL) CG 9121A")
    end

    it "returns nil on API error" do
      stub_request(:post, api_url).to_return(status: 400, body: "Bad request")

      expect { subject.annotate_file }.to raise_error(HTTP::ResponseError, /Request failed with status 400/)
    end

    it "returns nil on malformed JSON response" do
      bad_response = {
        candidates: [{
          content: {
            parts: [{ text: "not valid json {{{" }],
          },
        }],
      }

      stub_request(:post, api_url).to_return(
        status: 200,
        body: bad_response.to_json,
        headers: { "Content-Type" => "application/json" },
      )

      expect { subject.annotate_file }.to raise_error(HTTP::ResponseError)
    end

    it "sends image as base64 inline data" do
      stub_request(:post, api_url)
        .to_return(
          status: 200,
          body: gemini_response.to_json,
          headers: { "Content-Type" => "application/json" },
        )

      subject.annotate_file

      expect(WebMock).to(have_requested(:post, api_url).with do |req|
        body = JSON.parse(req.body)
        parts = body.dig("contents", 0, "parts")
        parts.any? { |p| p.dig("inline_data", "mime_type") == "image/jpeg" } &&
          parts.any? { |p| p.dig("inline_data", "data").present? }
      end)
    end
  end

  describe "#annotate_object" do
    let(:url) { "https://images.weg.li/photo.jpg" }

    it "sends a cloudflare URI via file_data instead of downloading bytes in production" do
      stub_request(:post, api_url).to_return(
        status: 200,
        body: gemini_response.to_json,
        headers: { "Content-Type" => "application/json" },
      )

      subject.annotate_object(url)

      expect(WebMock).to(have_requested(:post, api_url).with do |req|
        body = JSON.parse(req.body)
        parts = body.dig("contents", 0, "parts")
        file_part = parts.find { |p| p.key?("file_data") }
        file_part.present? &&
          file_part.dig("file_data", "file_uri") =~ %r{https://images\.weg\.li} &&
          file_part.dig("file_data", "mime_type") == "image/jpeg"
      end)
    end

    it "does not send inline_data" do
      stub_request(:post, api_url).to_return(
        status: 200,
        body: gemini_response.to_json,
        headers: { "Content-Type" => "application/json" },
      )

      subject.annotate_object(url)

      expect(WebMock).to(have_requested(:post, api_url).with do |req|
        body = JSON.parse(req.body)
        parts = body.dig("contents", 0, "parts")
        parts.none? { |p| p.key?("inline_data") }
      end)
    end
  end

  describe "model resolution" do
    after { ENV.delete("GEMINI_MODEL") }

    it "resolves short names to full model IDs" do
      ["gemini-flash-latest", "gemini-3-flash-preview"].each do |model|
        ENV["GEMINI_MODEL"] = model
        annotator = described_class.new

        stub_request(:post, "https://generativelanguage.googleapis.com/v1beta/models/#{model}:generateContent")
          .to_return(status: 200, body: { candidates: [{ content: { parts: [{ text: { vehicles: [] }.to_json }] } }] }.to_json)

        annotator.annotate_file
        expect(WebMock).to have_requested(:post, /#{model}/)
      end
    end

    it "passes through full model IDs" do
      ENV["GEMINI_MODEL"] = "gemini-3-flash-preview"

      stub_request(:post, /gemini-3-flash-preview/)
        .to_return(status: 200, body: { candidates: [{ content: { parts: [{ text: { vehicles: [] }.to_json }] } }] }.to_json)

      subject.annotate_file
      expect(WebMock).to have_requested(:post, /gemini-3-flash-preview/)
    end

    it "defaults to 2.5" do
      ENV.delete("GEMINI_MODEL")

      stub_request(:post, /gemini-2.5-flash/)
        .to_return(status: 200, body: { candidates: [{ content: { parts: [{ text: { vehicles: [] }.to_json }] } }] }.to_json)

      subject.annotate_file
      expect(WebMock).to have_requested(:post, /gemini-2.5-flash/)
    end
  end

  describe "#read_vehicle" do
    def stub_reading(reading)
      body = { candidates: [{ content: { parts: [{ text: reading.to_json }] } }] }
      stub_request(:post, api_url).to_return(status: 200, body: body.to_json, headers: { "Content-Type" => "application/json" })
    end

    it "reads plate, brand and color and keeps historic suffixes" do
      stub_reading(registration: "D AK 313H", country: "D", readable: true, brand: "Mercedes-Benz", color: "beige")

      result = subject.read_vehicle(file_fixture("mercedes.jpg").binread)

      expect(result).to include("registration" => "D AK 313H", "brand" => "Mercedes-Benz", "color" => "beige", "model_version" => model)
      expect(WebMock).to(have_requested(:post, api_url).with do |req|
        body = JSON.parse(req.body)
        body.dig("contents", 0, "parts", 1, "text").include?("vehicle around its license plate") &&
          body.dig("generationConfig", "responseSchema", "required") == %w[registration country readable brand color]
      end)
    end

    it "prefixes foreign plates with their country" do
      stub_reading(registration: "CG 9121A", country: "PL", readable: true, brand: "Opel", color: "gray")

      expect(subject.read_vehicle("jpeg")["registration"]).to eql("(PL) CG 9121A")
    end
  end
end
