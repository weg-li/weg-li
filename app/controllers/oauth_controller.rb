# frozen_string_literal: true

class OauthController < ApplicationController
  skip_forgery_protection only: :token

  def authorize
    unless valid_authorization_request?
      return render plain: "Invalid OAuth authorization request", status: :bad_request
    end

    unless signed_in?
      session[:oauth_authorize_params] = authorization_params
      return redirect_to login_path
    end

    code = SecureRandom.urlsafe_base64(48)
    OauthAuthorizationCode.create!(
      user: current_user,
      code_digest: digest(code),
      client_id: params[:client_id],
      redirect_uri: params[:redirect_uri],
      code_challenge: params[:code_challenge],
      expires_at: 10.minutes.from_now,
    )

    uri = URI.parse(params[:redirect_uri])
    query = Rack::Utils.parse_nested_query(uri.query)
    query["code"] = code
    query["state"] = params[:state] if params[:state].present?
    uri.query = Rack::Utils.build_nested_query(query)
    redirect_to uri.to_s, allow_other_host: true
  rescue URI::InvalidURIError
    render plain: "Invalid redirect_uri", status: :bad_request
  end

  def token
    unless params[:grant_type] == "authorization_code"
      return render_oauth_error("unsupported_grant_type")
    end

    authorization = OauthAuthorizationCode.usable.find_by(
      code_digest: digest(params[:code].to_s),
      client_id: params[:client_id],
      redirect_uri: params[:redirect_uri],
    )
    unless authorization && pkce_valid?(authorization.code_challenge, params[:code_verifier])
      return render_oauth_error("invalid_grant")
    end

    authorization.update!(used_at: Time.current)
    api_token = authorization.user.api_token
    render json: {
      access_token: api_token,
      token_type: "Bearer",
      api_token:,
    }
  end

  private

  def authorization_params
    params.permit(:response_type, :client_id, :redirect_uri, :state, :code_challenge, :code_challenge_method).to_h
  end

  def valid_authorization_request?
    return false unless params[:response_type] == "code"
    return false unless params[:code_challenge_method] == "S256"
    return false unless params[:code_challenge].to_s.match?(/\A[A-Za-z0-9_-]{43}\z/)

    registered_redirect_uris.key?(params[:client_id].to_s) &&
      registered_redirect_uris.fetch(params[:client_id]).include?(params[:redirect_uri])
  end

  def registered_redirect_uris
    JSON.parse(ENV.fetch("OAUTH_CLIENTS", "{}"))
  end

  def pkce_valid?(challenge, verifier)
    return false unless verifier.to_s.match?(/\A[A-Za-z0-9._~-]{43,128}\z/)

    Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false) == challenge
  end

  def digest(value)
    Digest::SHA256.hexdigest(value)
  end

  def render_oauth_error(error)
    render json: { error: }, status: :bad_request
  end
end
