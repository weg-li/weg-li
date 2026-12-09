# frozen_string_literal: true

require "spec_helper"

describe "brands", type: :request do
  before do
    @brand = Fabricate(:brand)
  end

  context "brands#new" do
    it "renders the form" do
      get new_brand_path

      expect(response).to be_successful
      assert_select "h2", "weg.li Marken"
    end
  end

  context "brands#create" do
    it "creates a brand" do
      params = { brand: Fabricate.attributes_for(:brand).slice(:name, :kind, :models) }

      expect do
        post(brands_path, params:)
      end.to change { Brand.count }.by(1)

      expect(response).to be_a_redirect
    end

    it "handles missing models" do
      params = { brand: Fabricate.attributes_for(:brand).slice(:name, :kind) }

      expect do
        post(brands_path, params:)
      end.to change { Brand.count }.by(1)

      expect(Brand.order(:created_at).last.models).to eq([])
      expect(response).to be_a_redirect
    end

    it "splits model names on pipes, commas, and semicolons without splitting spaces" do
      params = {
        brand: Fabricate.attributes_for(:brand).slice(:name, :kind).merge(models: "Model One|Model Two,Model Three; Model Four"),
      }

      post(brands_path, params:)

      expect(Brand.order(:created_at).last.models).to eq(["Model One", "Model Two", "Model Three", "Model Four"])
    end
  end

  context "brands#index" do
    it "paginates brands" do
      get brands_path

      expect(response).to be_successful
      assert_select "h2", "weg.li Marken"
    end

    it "renders brands as json" do
      get brands_path(format: :json)

      expect(response).to be_successful
      assert JSON.parse(response.body)
    end
  end

  context "brands#show" do
    it "shows a brand" do
      get brand_path(@brand)

      expect(response).to be_successful
      assert_select "h2", "weg.li Marken"
    end

    it "permanently redirects old logo urls to the public logo" do
      %i[jpg png].each do |format|
        get brand_path(@brand, format:)

        expect(response).to have_http_status(:moved_permanently)
        expect(response).to redirect_to(@brand.url)
      end
    end
  end

  context "brands#edit" do
    it "shows a brand" do
      get edit_brand_path(@brand)

      expect(response).to be_successful
      assert_select "h2", "weg.li Marken"
    end
  end

  context "brands#update" do
    it "updates a brand" do
      params = { brand: Fabricate.attributes_for(:brand) }

      patch(brand_path(@brand), params:)
      expect(response).to be_a_redirect
    end
  end
end
