# frozen_string_literal: true

require "spec_helper"

describe NoticeRedactor do
  let(:notice) { Fabricate.create(:notice, registration: "RD WN 200") }
  let(:photo) { notice.photos.first }
  let(:redactor) { NoticeRedactor.new(notice) }
  let(:original_checksum) { photo.blob.checksum }

  before do
    allow_any_instance_of(PhotoRedactor).to receive(:regions).and_return([[100, 100, 300, 200]])
  end

  it "replaces the photo with a redacted copy and keeps the original privately" do
    original_checksum

    redactor.redact(photo, "mask")

    photo.reload
    expect(photo.blob.checksum).not_to eql(original_checksum)
    expect(photo.filename.to_s).to eql("mercedes.jpg")
    expect(redactor.original(photo).blob.checksum).to eql(original_checksum)
    expect(notice.original_photos.count).to eql(1)
    expect(notice.data_sets.redaction.sole.data).to include("mode" => "mask", "regions" => [[100, 100, 300, 200]])
  end

  it "passes the offender's plate on, so it stays readable" do
    expect_any_instance_of(PhotoRedactor).to receive(:regions).with(anything, keep: ["RD WN 200"]).and_return([])

    redactor.redact(photo, "blur")
  end

  it "redacts again from the original and drops the previous copy" do
    redactor.redact(photo, "mask")
    first_copy = photo.reload.blob

    redactor.redact(photo, "blur")

    expect(photo.reload.blob).not_to eql(first_copy)
    expect(notice.original_photos.count).to eql(1)
    expect(notice.data_sets.redaction.sole.data["mode"]).to eql("blur")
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
end
