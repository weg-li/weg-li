import os

from appsignal import Appsignal

appsignal = Appsignal(
    active=os.environ.get("APPSIGNAL_ACTIVE", "false").lower() == "true",
    environment=os.environ.get("APPSIGNAL_APP_ENV", "development"),
    name=os.environ.get("APPSIGNAL_APP_NAME", "weg-li"),
    push_api_key=os.environ.get("APPSIGNAL_PUSH_API_KEY", ""),
    send_params=os.environ.get("APPSIGNAL_SEND_PARAMS", "false").lower() == "true",
)
