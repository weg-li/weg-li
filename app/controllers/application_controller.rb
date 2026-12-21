# frozen_string_literal: true

class ApplicationController < ActionController::Base
  include ListParamNormalization
  include UserHandling
  include Slack::Slackable

  protect_from_forgery with: :exception

  helper_method :signed_in_alias?, :signed_in?, :admin?, :access?, :current_user

  rescue_from ActionController::InvalidAuthenticityToken, with: :session_expired
  rescue_from ActionController::UnknownFormat, with: :_404
  rescue_from ActiveRecord::RecordNotFound, with: :_404

  private

  def oauth_authorize_redirect(default)
    oauth_params = session.delete(:oauth_authorize_params)
    oauth_params.present? ? oauth_authorize_path(oauth_params) : default
  end

  def since_param(default)
    value = params[:since].to_s
    return default unless value.match?(/\A[1-9]\d*\z/)

    [value.to_i, 365].min
  end

  def session_expired
    redirect_to login_path, alert: "Ihre Sitzung ist abgelaufen"
  end

  def _404(exception = nil)
    Rails.logger.warn exception if exception.present?
    Rails.logger.warn "head 404 with params #{params}"

    render template: "errors/not_found", status: 404, layout: "application", content_type: "text/html"
  end
end
