# frozen_string_literal: true

require "spec_helper"

describe "districts", type: :request do
  before do
    @district = Fabricate(:district)
  end

  context "districts#new" do
    it "renders the form" do
      get new_district_path

      expect(response).to be_successful
      assert_select "h2", "weg.li Bezirke"
    end
  end

  context "districts#create" do
    it "does not create a district without login" do
      params = { district: Fabricate.attributes_for(:district) }

      expect do
        post(districts_path, params:)
      end.not_to(change { District.count })

      expect(response).to be_a_redirect
    end

    it "creates a district" do
      login
      params = { district: Fabricate.attributes_for(:district) }

      expect do
        post(districts_path, params:)
      end.to change { District.count }.by(1)

      expect(response).to be_a_redirect
    end

    it "handles missing prefixes and parts" do
      login
      params = { district: Fabricate.attributes_for(:district).except(:prefixes, :parts) }

      expect do
        post(districts_path, params:)
      end.to change { District.count }.by(1)

      district = District.order(:created_at).last
      expect(district.prefixes).to eq([])
      expect(district.parts).to eq([])
      expect(response).to be_a_redirect
    end
  end

  context "districts#index" do
    it "paginates districts" do
      get districts_path

      expect(response).to be_successful
      assert_select "h2", "weg.li Bezirke"
    end

    it "renders districts as json" do
      get districts_path(format: :json)

      expect(response).to be_successful
      assert JSON.parse(response.body)
    end

    it "renders districts as csv" do
      get districts_path(format: :csv)

      expect(response).to be_successful
      assert CSV.parse(response.body)
    end
  end

  context "districts#show" do
    it "shows a district" do
      get district_path(@district)

      expect(response).to be_successful
      assert_select "h2", "weg.li Bezirke"
    end

    it "limits an excessive since parameter" do
      get district_path(@district, since: "15586052")

      expect(response).to be_successful
    end

    it "renders a district as json" do
      get district_path(@district, format: :json)

      expect(response).to be_successful
      assert JSON.parse(response.body)
    end
  end

  context "districts#edit" do
    it "shows a district" do
      get edit_district_path(@district)

      expect(response).to be_successful
      assert_select "h2", "weg.li Bezirke"
    end
  end

  context "districts#update" do
    with_versioning do
      it "updates a district" do
        login
        params = { district: Fabricate.attributes_for(:district) }

        expect do
          patch(district_path(@district), params:)
        end.to change { PaperTrail::Version.count }.by(1)

        expect(response).to be_a_redirect
      end
    end
  end
end
