# frozen_string_literal: true

require "spec_helper"

describe NoticeRedactor do
  let(:notice) { Fabricate.create(:notice, registration: "RD WN 200") }
  let(:photo) { notice.photos.first }
  let(:redactor) { NoticeRedactor.new(notice) }
  let(:original_checksum) { photo.blob.checksum }
  let(:vision) { instance_double(VisionClient) }
  let(:analysis) do
    {
      "plates" => [{ "box" => [100, 100, 300, 200], "text" => "HHXY42" }, { "box" => [1739, 2375, 2270, 2565], "text" => "RDWN200" }],
      "faces" => [{ "box" => [10, 10, 20, 20] }],
    }
  end

  before do
    allow(VisionClient).to receive(:new).and_return(vision)
    allow(vision).to receive(:analyze).and_return(analysis)
    allow(vision).to receive(:redact) { |_source, _regions, mode| "redacted #{mode}" }
  end

  it "replaces the photo with a redacted copy and keeps the original privately" do
    original_checksum

    redactor.redact(photo, "mask")

    photo.reload
    expect(photo.blob.download).to eql("redacted mask")
    expect(photo.filename.to_s).to eql("mercedes.jpg")
    expect(redactor.original(photo).blob.checksum).to eql(original_checksum)
    expect(notice.original_photos.count).to eql(1)
    expect(notice.data_sets.redaction.sole.data).to include("mode" => "mask", "regions" => [[100, 100, 300, 200], [10, 10, 20, 20]])
  end

  it "hides other plates and faces but not the offender's plate" do
    source = photo.blob

    redactor.redact(photo, "blur")

    expect(vision).to have_received(:analyze).with([source])
    expect(vision).to have_received(:redact).with(source, [[100, 100, 300, 200], [10, 10, 20, 20]], "blur")
  end

  it "leaves plates alone without a known offender plate" do
    notice.update_columns(registration: nil)

    redactor.redact(photo, "blur")

    expect(vision).to have_received(:redact).with(anything, [[10, 10, 20, 20]], "blur")
  end

  it "redacts again from the original and drops the previous copy" do
    original = photo.blob
    redactor.redact(photo, "mask")
    first_copy = photo.reload.blob

    redactor.redact(photo, "blur")

    expect(vision).to have_received(:redact).with(original, anything, "blur")
    expect(photo.reload.blob.download).to eql("redacted blur")
    expect(notice.original_photos.count).to eql(1)
    expect(ActiveStorage::PurgeJob).to have_been_enqueued.with(first_copy)
  end

  it "restores the original" do
    original_checksum
    redactor.redact(photo, "mask")

    redactor.restore(photo.reload)

    expect(photo.reload.blob.checksum).to eql(original_checksum)
    expect(notice.original_photos.count).to eql(0)
    expect(notice.data_sets.redaction).to be_empty
    expect(redactor).not_to be_redacted(photo)
  end

  it "discards the original with a deleted photo" do
    redactor.redact(photo, "mask")
    original = redactor.original(photo.reload)

    redactor.discard(photo)

    expect(ActiveStorage::PurgeJob).to have_been_enqueued.with(original.blob)
    expect(notice.data_sets.redaction).to be_empty
  end

  it "rejects unknown modes" do
    expect { redactor.redact(photo, "paint") }.to raise_error(ArgumentError)
  end
end
