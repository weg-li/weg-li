# frozen_string_literal: true

require "spec_helper"

describe VisionClient do
  let(:notice) { Fabricate.create(:notice) }
  let(:photo) { notice.photos.first }

  around do |example|
    ENV["VISION_URL"] = "http://vision.test"
    ENV["VISION_TOKEN"] = "vision-token"
    example.run
  ensure
    ENV.delete("VISION_URL")
    ENV.delete("VISION_TOKEN")
  end

  it "sends blob keys and maps photo indexes back to the attachments" do
    body = { plates: [{ photo: 0, box: [1, 2, 3, 4], text: "RDWN200" }], faces: [], ambiguous: false,
             candidates: [{ photo: 0, box: [1, 2, 3, 4], text: "RDWN200", crop: "Y3JvcA==" }] }
    request = stub_request(:post, "http://vision.test/analyze")
                .with(headers: { "Authorization" => "Bearer vision-token" }, body: { photos: [{ key: photo.key }] }.to_json)
                .to_return(body: body.to_json, headers: { "Content-Type" => "application/json" })

    result = subject.analyze([photo])

    expect(request).to have_been_requested
    expect(result["plates"].first["photo"]).to eql(photo)
    expect(result["candidates"].first).to include("photo" => photo, "crop" => "Y3JvcA==")
  end

  it "returns the redacted JPEG" do
    stub_request(:post, "http://vision.test/redact")
      .with(body: { photo: { key: photo.key }, regions: [[1, 2, 3, 4]], mode: "mask" }.to_json)
      .to_return(body: "jpeg", headers: { "Content-Type" => "image/jpeg" })

    expect(subject.redact(photo, [[1, 2, 3, 4]], "mask")).to eql("jpeg")
  end

  it "raises on errors and timeouts" do
    stub_request(:post, "http://vision.test/analyze").to_return(status: 503)
    expect { subject.analyze([photo]) }.to raise_error(VisionClient::Error, /503/)

    stub_request(:post, "http://vision.test/analyze").to_timeout
    expect { subject.analyze([photo]) }.to raise_error(VisionClient::Error)
  end

  it "is only configured with URL and token" do
    expect(VisionClient).to be_configured
    ENV.delete("VISION_TOKEN")
    expect(VisionClient).not_to be_configured
  end
end
