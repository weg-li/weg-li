import base64
import io

import pytest
from fastapi.testclient import TestClient
from PIL import Image

import app
from test_pipeline import FIXTURE, models

AUTH = {"Authorization": "Bearer secret"}


@pytest.fixture
def client(monkeypatch):
    monkeypatch.setenv("VISION_TOKEN", "secret")
    monkeypatch.setattr(app, "fetch", lambda photo: FIXTURE.read_bytes())
    return TestClient(app.app)


def test_rejects_missing_or_wrong_token(client, monkeypatch):
    body = {"photos": [{"key": "a"}]}
    assert client.post("/analyze", json=body).status_code == 401
    assert client.post("/analyze", json=body, headers={"Authorization": "Bearer nope"}).status_code == 401
    monkeypatch.setenv("VISION_TOKEN", "")
    assert client.post("/analyze", json=body, headers={"Authorization": "Bearer "}).status_code == 401


@models
def test_analyze_returns_plates_and_vehicle_crops(client):
    response = client.post("/analyze", json={"photos": [{"key": "a"}, {"key": "b"}]}, headers=AUTH)

    assert response.status_code == 200
    result = response.json()
    assert [(p["photo"], p["text"]) for p in result["plates"]] == [(0, "RDWN200"), (1, "RDWN200")]
    assert result["faces"] == []
    assert result["ambiguous"] is False
    assert len(result["candidates"]) == 1
    crop = Image.open(io.BytesIO(base64.b64decode(result["candidates"][0]["crop"])))
    assert crop.format == "JPEG" and 1000 < max(crop.size) <= 1600


def test_redact_returns_jpeg(client):
    response = client.post("/redact", json={"photo": {"key": "a"}, "regions": [[10, 10, 60, 60]], "mode": "mask"}, headers=AUTH)

    assert response.status_code == 200
    assert response.headers["content-type"] == "image/jpeg"
    assert client.post("/redact", json={"photo": {"key": "a"}, "regions": [], "mode": "paint"}, headers=AUTH).status_code == 422


def test_fetch_refuses_urls_unless_allowed(monkeypatch):
    monkeypatch.delenv("ALLOW_URLS", raising=False)
    with pytest.raises(app.HTTPException):
        app.fetch(app.PhotoRef(url="http://example.com/a.jpg"))
