# frozen_string_literal: true

require "spec_helper"

describe "passkeys", type: :request do
  describe "POST /auth/passkeys/authentication_options" do
    it "returns a usernameless authentication challenge" do
      post passkey_authentication_options_path

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include("challenge")
      expect(response.parsed_body["userVerification"]).to eq("required")
    end
  end

  describe "POST /auth/passkeys/authenticate" do
    it "rejects a login without a fresh challenge" do
      post passkey_authenticate_path, params: { credential: {} }, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to include("error")
    end

    it "rejects an expired challenge" do
      post passkey_authentication_options_path

      travel 6.minutes do
        post passkey_authenticate_path, params: { credential: {} }, as: :json
      end

      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe "POST /auth/passkeys/registration_options" do
    it "requires a signed-in user" do
      post passkey_registration_options_path

      expect(response).to be_a_redirect
      expect(response).to redirect_to(login_path)
    end

    it "returns registration options for a signed-in user" do
      user = login

      post passkey_registration_options_path

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("user", "name")).to eq(user.email)
      expect(response.parsed_body.dig("authenticatorSelection", "residentKey")).to eq("required")
    end
  end

  describe "GET /auth/login" do
    it "renders the passkey login option" do
      get login_path

      expect(response).to have_http_status(:ok)
      assert_select("[data-passkey-login]")
    end
  end

  describe "GET /user/edit" do
    it "shows passkey enrollment to the signed-in user" do
      login
      get edit_user_path

      expect(response).to have_http_status(:ok)
      assert_select("[data-passkey-registration]")
    end
  end
end
