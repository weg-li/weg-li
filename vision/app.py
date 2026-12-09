"""HTTP API of the vision service.

POST /analyze  photos of one notice -> plates, faces, offender choice, vehicle crops
POST /redact   one photo and regions to hide -> redacted JPEG

Photos are referenced by Active Storage blob key (read from the GCS bucket) or,
outside production, by URL. Requests need `Authorization: Bearer $VISION_TOKEN`.
"""

import base64
import hmac
import json
import os
import threading
from functools import cache

import httpx
from fastapi import Depends, FastAPI, Header, HTTPException, Response
from pydantic import BaseModel, Field

import pipeline

APPSIGNAL_ACTIVE = os.environ.get("APPSIGNAL_ACTIVE", "false").lower() == "true"
if APPSIGNAL_ACTIVE:
    import appsignal

    appsignal.start()

app = FastAPI(title="weg.li vision")
# Vehicle crops are returned for the offender and this many runner-ups, so the caller
# can break a tie without a second request.
CROP_CANDIDATES = 3
# One photo job at a time per instance keeps peak memory near 400 MB; scale with instances.
work = threading.Lock()


class PhotoRef(BaseModel):
    key: str | None = Field(None, description="Active Storage blob key in the bucket")
    url: str | None = Field(None, description="Image URL, only when ALLOW_URLS is set")


class AnalyzeRequest(BaseModel):
    photos: list[PhotoRef] = Field(min_length=1, max_length=20)
    faces: bool = True


class RedactRequest(BaseModel):
    photo: PhotoRef
    regions: list[list[int]]
    mode: str = "blur"


def authorize(authorization: str = Header("")):
    token = os.environ.get("VISION_TOKEN", "")
    if not token or not hmac.compare_digest(authorization, f"Bearer {token}"):
        raise HTTPException(401)


@cache
def bucket():
    from google.cloud import storage

    # The Rails app keeps the service account key itself in this variable, not a path to it.
    credentials = os.environ.get("GOOGLE_APPLICATION_CREDENTIALS", "")
    if credentials.lstrip().startswith("{"):
        client = storage.Client.from_service_account_info(json.loads(credentials))
    else:
        client = storage.Client()
    return client.bucket(os.environ["GCS_BUCKET"])


def fetch(photo: PhotoRef):
    if photo.key:
        return bucket().blob(photo.key).download_as_bytes()
    if photo.url and os.environ.get("ALLOW_URLS"):
        response = httpx.get(photo.url, timeout=30, follow_redirects=True)
        response.raise_for_status()
        return response.content
    raise HTTPException(422, "photo needs a key (or a url with ALLOW_URLS)")


def plate_json(plate):
    return {"photo": plate.photo, "box": plate.box, "text": plate.text, "confidence": round(plate.confidence, 3)}


@app.get("/health")
def health():
    return {"ok": all(pipeline.model_path(name).exists() for name in pipeline.active_model_names())}


@app.post("/analyze", dependencies=[Depends(authorize)])
def analyze(request: AnalyzeRequest):
    with work:
        return analyze_photos(request)


def analyze_photos(request):
    # One decoded photo at a time (about 36 MB each at 12 MP); the photos holding crop
    # candidates are fetched again afterwards.
    plates, faces = [], []
    for index, photo in enumerate(request.photos):
        image = pipeline.decode(fetch(photo))
        plates += pipeline.detect_plates(image, index)
        if request.faces:
            faces += [{"photo": index, "box": box, "score": round(score, 3)} for box, score in pipeline.detect_faces(image)]
        del image
    subject = pipeline.choose_subject(plates)
    candidates = []
    if subject:
        chosen = subject.candidates[:CROP_CANDIDATES]
        crops = {}
        for index in {plate.photo for plate in chosen}:
            image = pipeline.decode(fetch(request.photos[index]))
            for plate in chosen:
                if plate.photo == index:
                    crops[id(plate)] = pipeline.vehicle_crop(image, plate.box)
            del image
        candidates = [{**plate_json(plate), "crop": base64.b64encode(crops[id(plate)]).decode()} for plate in chosen]
    return {
        "plates": [plate_json(plate) for plate in plates],
        "faces": faces,
        "ambiguous": bool(subject and subject.ambiguous),
        # Best first: the offender, then runner-ups for breaking a tie.
        "candidates": candidates,
    }


@app.post("/redact", dependencies=[Depends(authorize)])
def redact(request: RedactRequest):
    try:
        with work:
            jpeg = pipeline.redact(fetch(request.photo), request.regions, request.mode)
    except ValueError as error:
        raise HTTPException(422, str(error)) from None
    return Response(jpeg, media_type="image/jpeg")


if APPSIGNAL_ACTIVE:
    from opentelemetry.instrumentation.fastapi import FastAPIInstrumentor

    FastAPIInstrumentor().instrument_app(app)
