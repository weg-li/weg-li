function encodeBuffer(buffer) {
  const bytes = new Uint8Array(buffer);
  let binary = "";
  bytes.forEach((byte) => {
    binary += String.fromCharCode(byte);
  });
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function decodeBuffer(value) {
  const base64 = value.replace(/-/g, "+").replace(/_/g, "/");
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) {
    bytes[index] = binary.charCodeAt(index);
  }
  return bytes;
}

function creationOptions(options) {
  const publicKey = options;
  publicKey.challenge = decodeBuffer(publicKey.challenge);
  publicKey.user.id = decodeBuffer(publicKey.user.id);
  publicKey.excludeCredentials = (publicKey.excludeCredentials || []).map((credential) => ({
    ...credential,
    id: decodeBuffer(credential.id),
  }));
  return publicKey;
}

function requestOptions(options) {
  const publicKey = options;
  publicKey.challenge = decodeBuffer(publicKey.challenge);
  publicKey.allowCredentials = (publicKey.allowCredentials || []).map((credential) => ({
    ...credential,
    id: decodeBuffer(credential.id),
  }));
  return publicKey;
}

function credentialJSON(credential) {
  const response = {
    clientDataJSON: encodeBuffer(credential.response.clientDataJSON),
  };
  if (credential.response.attestationObject) {
    response.attestationObject = encodeBuffer(credential.response.attestationObject);
    response.transports = credential.response.getTransports?.() || [];
  } else {
    response.authenticatorData = encodeBuffer(credential.response.authenticatorData);
    response.signature = encodeBuffer(credential.response.signature);
    response.userHandle = credential.response.userHandle ? encodeBuffer(credential.response.userHandle) : null;
  }

  return {
    id: credential.id,
    rawId: encodeBuffer(credential.rawId),
    type: credential.type,
    response,
    clientExtensionResults: credential.getClientExtensionResults(),
    authenticatorAttachment: credential.authenticatorAttachment,
  };
}

async function postJSON(url, body = {}) {
  const response = await fetch(url, {
    method: "POST",
    credentials: "same-origin",
    headers: {
      "Content-Type": "application/json",
      "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]').content,
    },
    body: JSON.stringify(body),
  });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || "Anmeldung fehlgeschlagen.");
  return data;
}

function setStatus(element, message) {
  element.replaceChildren(document.createTextNode(message));
}

document.addEventListener("DOMContentLoaded", () => {
  const loginButton = document.querySelector("[data-passkey-login]");
  const registerButton = document.querySelector("[data-passkey-register]");
  if (!loginButton && !registerButton) return;

  if (!window.PublicKeyCredential) {
    [loginButton, registerButton].filter(Boolean).forEach((button) => {
      button.setAttribute("disabled", "");
      const status = button.parentElement.querySelector("[data-passkey-status]") || button.closest(".panel").querySelector("[data-passkey-status]");
      if (status) setStatus(status, "Passkeys werden von diesem Browser nicht unterstützt.");
    });
    return;
  }

  if (loginButton) {
    loginButton.addEventListener("click", async () => {
      const status = loginButton.parentElement.querySelector("[data-passkey-status]");
      loginButton.disabled = true;
      try {
        setStatus(status, "Passkey wird angefordert …");
        const options = await postJSON(loginButton.dataset.optionsUrl);
        const credential = await navigator.credentials.get({ publicKey: requestOptions(options) });
        const result = await postJSON(loginButton.dataset.verifyUrl, { credential: credentialJSON(credential) });
        window.location.assign(result.redirect_url);
      } catch (error) {
        setStatus(status, error.message);
      } finally {
        loginButton.disabled = false;
      }
    });
  }

  if (registerButton) {
    registerButton.addEventListener("click", async () => {
      const container = registerButton.closest("[data-passkey-registration]");
      const status = container.querySelector("[data-passkey-status]");
      registerButton.disabled = true;
      try {
        setStatus(status, "Passkey wird eingerichtet …");
        const options = await postJSON(container.dataset.optionsUrl);
        const credential = await navigator.credentials.create({ publicKey: creationOptions(options) });
        await postJSON(container.dataset.createUrl, {
          credential: credentialJSON(credential),
          name: container.querySelector("[data-passkey-name]").value,
        });
        window.location.reload();
      } catch (error) {
        setStatus(status, error.message);
      } finally {
        registerButton.disabled = false;
      }
    });
  }
});
