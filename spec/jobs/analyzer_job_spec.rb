# frozen_string_literal: true

require "spec_helper"

describe AnalyzerJob do
  context "perform" do
    let(:notice) { Fabricate.create(:notice) }

    before do
      stub_request(:get, /images\.weg\.li/).to_return(status: 200, body: file_fixture("mercedes.jpg").read)
      allow(PlateReader).to receive(:available?).and_return(false)
    end

    it "should analyze the image" do
      job = AnalyzerJob.new
      annotator = instance_double(GeminiAnnotator, annotate_object: { registrations: ["registration"], brands: ["brand"], colors: ["color"] })
      allow(job).to receive(:gemini_annotator).and_return(annotator)

      expect do
        job.perform(notice)
      end.to change {
        notice.data_sets.count
      }.by(3)
    end

    it "should assign the blueprint" do
      job = AnalyzerJob.new
      annotator = instance_double(GeminiAnnotator, annotate_object: { registrations: ["registration"], brands: ["brand"], colors: ["color"] })
      allow(job).to receive(:gemini_annotator).and_return(annotator)

      blueprint = Fabricate(:blueprint, user: notice.user)
      notice.update!(blueprint:)
      job.perform(notice)
      expect(notice.note).to eq(blueprint.note)
    end

    it "should continue if there is a timeout" do
      job = AnalyzerJob.new
      annotator = instance_double(GeminiAnnotator)
      expect(annotator).to receive(:annotate_object).and_raise(HTTP::TimeoutError.new("execution expired"))
      allow(job).to receive(:gemini_annotator).and_return(annotator)

      expect do
        job.perform(notice)
      end.to change {
        notice.data_sets.count
      }.by(2)
    end

    context "with plate reading" do
      let(:annotator) { instance_double(GeminiAnnotator) }
      let(:job) { AnalyzerJob.new.tap { |job| allow(job).to receive(:gemini_annotator).and_return(annotator) } }
      let(:reading) { { "registration" => "RD WN 200", "country" => "D", "readable" => true, "brand" => "Mercedes-Benz", "color" => "white" } }

      before do
        allow(PlateReader).to receive(:available?).and_call_original
        skip "run rake plates:download_models" unless PlateReader.available?

        notice.user.update!(from_recognition: true)
        notice.update_columns(registration: nil, brand: nil, color: nil)
        allow(annotator).to receive(:read_vehicle).and_return(reading)
      end

      it "reads the vehicle from a crop without sending the whole photo" do
        expect(annotator).not_to receive(:annotate_object)

        job.perform(notice)

        expect(notice.reload).to have_attributes(registration: "RD WN 200", brand: "Mercedes-Benz", color: "white")
        expect(notice.data_sets.vehicle_crop.sole.data).to include("local_ocr" => "RDWN200", "ambiguous" => false)
        expect(notice.suggested_registrations).to eql(["RD WN 200"])
      end

      it "keeps a registration entered by the user" do
        notice.update_columns(registration: "HH XY 42")

        job.perform(notice)

        expect(notice.reload.registration).to eql("HH XY 42")
      end

      it "sends the whole photos when no plate is found" do
        allow_any_instance_of(PlateReader).to receive(:detect).and_return([])
        whole_photo = { "vehicles" => [{ "registration" => "RD WN 280", "brand" => "Mercedes-Benz", "color" => "white", "is_likely_subject" => true }] }
        allow(annotator).to receive(:annotate_object).and_return(whole_photo)

        job.perform(notice)

        expect(notice.reload.registration).to eql("RD WN 280")
        expect(annotator).not_to have_received(:read_vehicle)
      end
    end

    it "redacts the photos when the user asked for it" do
      job = AnalyzerJob.new
      notice.user.update!(analyzer: "no_analyzer", photo_redaction: "blur")
      allow(PhotoRedactor).to receive(:available?).and_return(true)
      expect_any_instance_of(NoticeRedactor).to receive(:redact).with(notice.photos.first, "blur")

      job.perform(notice)
    end

    it "should analyze the image without gemini" do
      job = AnalyzerJob.new
      notice.user.update!(analyzer: "no_analyzer")

      expect do
        job.perform(notice)
      end.to change {
        notice.data_sets.count
      }.by(2)
    end
  end
end
