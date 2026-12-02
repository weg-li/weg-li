# frozen_string_literal: true

require "spec_helper"

describe AnalyzerJob do
  context "perform" do
    let(:notice) { Fabricate.create(:notice) }

    before do
      stub_request(:get, /images\.weg\.li/).to_return(status: 200, body: file_fixture("mercedes.jpg").read)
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

    context "with the vision service" do
      let(:annotator) { instance_double(GeminiAnnotator) }
      let(:job) { AnalyzerJob.new.tap { |job| allow(job).to receive(:gemini_annotator).and_return(annotator) } }
      let(:reading) { { "registration" => "RD WN 200", "country" => "D", "readable" => true, "brand" => "Mercedes-Benz", "color" => "white" } }
      let(:whole_photo) { { "vehicles" => [{ "registration" => "RD WN 280", "brand" => "Mercedes-Benz", "color" => "white", "is_likely_subject" => true }] } }
      let(:crop) { Base64.strict_encode64("vehicle crop") }

      def candidate(text, box: [1739, 2375, 2270, 2565], crop: self.crop)
        { "photo" => 0, "box" => box, "text" => text, "confidence" => 0.9, "crop" => crop }
      end

      def analysis(candidates:, ambiguous: false)
        plates = candidates.map { |c| c.except("crop") }
        { "plates" => plates, "faces" => [], "ambiguous" => ambiguous, "candidates" => candidates }
      end

      def stub_vision(body, status: 200)
        stub_request(:post, "http://vision.test/analyze")
          .with(headers: { "Authorization" => "Bearer vision-token" })
          .to_return(status:, body: body.to_json, headers: { "Content-Type" => "application/json" })
      end

      around do |example|
        ENV["VISION_URL"] = "http://vision.test"
        ENV["VISION_TOKEN"] = "vision-token"
        example.run
      ensure
        ENV.delete("VISION_URL")
        ENV.delete("VISION_TOKEN")
      end

      before do
        notice.user.update!(from_recognition: true)
        notice.update_columns(registration: nil, brand: nil, color: nil)
        allow(annotator).to receive(:read_vehicle).and_return(reading)
      end

      it "reads the vehicle from the crop without sending the whole photo" do
        stub_vision(analysis(candidates: [candidate("RDWN200")]))
        expect(annotator).not_to receive(:annotate_object)

        job.perform(notice)

        expect(annotator).to have_received(:read_vehicle).with("vehicle crop")
        expect(notice.reload).to have_attributes(registration: "RD WN 200", brand: "Mercedes-Benz", color: "white")
        expect(notice.data_sets.vehicle_crop.sole).to have_attributes(keyable: notice.photos.first)
        expect(notice.data_sets.vehicle_crop.sole.data).to include("local_ocr" => "RDWN200", "ambiguous" => false)
        expect(notice.suggested_registrations).to eql(["RD WN 200"])
      end

      it "breaks a tie with the whole-photo reading" do
        stub_vision(analysis(ambiguous: true, candidates: [candidate("HHXY42", crop: Base64.strict_encode64("other")), candidate("RDWN280")]))
        allow(annotator).to receive(:annotate_object).and_return(whole_photo)

        job.perform(notice)

        expect(annotator).to have_received(:read_vehicle).with("vehicle crop")
        expect(notice.data_sets.vehicle_crop.sole.data).to include("local_ocr" => "RDWN280", "ambiguous" => true)
      end

      it "keeps a registration entered by the user" do
        stub_vision(analysis(candidates: [candidate("RDWN200")]))
        notice.update_columns(registration: "HH XY 42")

        job.perform(notice)

        expect(notice.reload.registration).to eql("HH XY 42")
      end

      it "sends the whole photos when no plate is found" do
        stub_vision(analysis(candidates: []))
        allow(annotator).to receive(:annotate_object).and_return(whole_photo)

        job.perform(notice)

        expect(notice.reload.registration).to eql("RD WN 280")
        expect(annotator).not_to have_received(:read_vehicle)
      end

      it "sends the whole photos when the service fails" do
        stub_vision({ detail: "boom" }, status: 500)
        allow(annotator).to receive(:annotate_object).and_return(whole_photo)

        job.perform(notice)

        expect(notice.reload.registration).to eql("RD WN 280")
      end
    end

    it "redacts the photos when the user asked for it" do
      job = AnalyzerJob.new
      notice.user.update!(analyzer: "no_analyzer", photo_redaction: "blur")
      allow(NoticeRedactor).to receive(:available?).and_return(true)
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
