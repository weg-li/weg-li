# frozen_string_literal: true

class PasskeysController < ApplicationController
  before_action :authenticate!, only: %i[registration_options create destroy]

  def registration_options
    current_user.update!(webauthn_user_handle: WebAuthn.generate_user_handle) if current_user.webauthn_user_handle.blank?

    options = WebAuthn::Credential.options_for_create(
      user: {
        id: current_user.webauthn_user_handle,
        name: current_user.email,
        display_name: current_user.nickname,
      },
      exclude: current_user.passkeys.pluck(:credential_id),
      authenticator_selection: {
        resident_key: "required",
        user_verification: "required",
      },
    )
    session[:passkey_registration] = {
      "challenge" => options.challenge,
      "user_id" => current_user.id,
      "expires_at" => 5.minutes.from_now.to_i,
    }

    render json: options
  end

  def create
    registration = session.delete(:passkey_registration)
    valid_registration =
      registration.present? &&
      registration["user_id"] == current_user.id &&
      registration["expires_at"].to_i > Time.current.to_i
    return render json: { error: "Die Passkey-Registrierung ist abgelaufen. Bitte erneut versuchen." }, status: :unprocessable_entity unless valid_registration

    credential = WebAuthn::Credential.from_create(params.require(:credential))
    credential.verify(registration["challenge"], user_verification: true)

    passkey = current_user.passkeys.build(
      credential_id: credential.id,
      public_key: credential.public_key,
      sign_count: credential.sign_count,
      name: params[:name].to_s.strip.presence || "Passkey",
    )
    unless passkey.save
      return render json: { error: passkey.errors.full_messages.to_sentence }, status: :unprocessable_entity
    end

    render json: { success: true }
  rescue WebAuthn::Error, ArgumentError, KeyError, TypeError, ActionController::ParameterMissing => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def destroy
    current_user.passkeys.find(params[:id]).destroy!

    redirect_to edit_user_path, notice: "Passkey entfernt"
  end

  def authentication_options
    options = WebAuthn::Credential.options_for_get(user_verification: "required")
    session[:passkey_authentication_challenge] = {
      "challenge" => options.challenge,
      "expires_at" => 5.minutes.from_now.to_i,
    }

    render json: options
  end

  def authenticate
    authentication = session.delete(:passkey_authentication_challenge)
    if authentication.blank? || authentication["expires_at"].to_i <= Time.current.to_i
      return render json: { error: "Der Passkey-Login ist abgelaufen. Bitte erneut versuchen." }, status: :unprocessable_entity
    end

    credential = WebAuthn::Credential.from_get(params.require(:credential))
    passkey = Passkey.find_by!(credential_id: credential.id)
    credential.verify(
      authentication["challenge"],
      public_key: passkey.public_key,
      sign_count: passkey.sign_count,
      user_verification: true,
    )

    expected_user_handle = passkey.user.webauthn_user_handle
    unless credential.user_handle.present? && expected_user_handle.present? &&
           ActiveSupport::SecurityUtils.secure_compare(credential.user_handle, expected_user_handle)
      return render json: { error: "Passkey-Login fehlgeschlagen. Bitte erneut versuchen." }, status: :unauthorized
    end

    passkey.update!(sign_count: credential.sign_count)
    sign_in(passkey.user)

    render json: { redirect_url: notices_path }
  rescue ActiveRecord::RecordNotFound, WebAuthn::Error, ArgumentError, KeyError, TypeError, ActionController::ParameterMissing
    render json: { error: "Passkey-Login fehlgeschlagen. Bitte erneut versuchen." }, status: :unauthorized
  end
end
