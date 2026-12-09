# weg.li vision service

Finds license plates and faces in evidence photos, picks the offender's plate and
returns a crop of that vehicle, and blurs or masks regions. It runs outside the Rails
workers, which do not have the memory for the models; Rails keeps the Gemini calls,
the decisions and storage.

Models (ONNX, MIT licensed, fetched with checksums at build time):

- plate detector: YOLOv9 from [open-image-models](https://github.com/ankandrew/open-image-models)
- plate OCR: CCT from [fast-plate-ocr](https://github.com/ankandrew/fast-plate-ocr)
- faces: [YuNet](https://github.com/opencv/opencv_zoo/tree/main/models/face_detection_yunet), via OpenCV

The service supports YOLOv9 input sizes 640 and 512, and CCT OCR sizes S and XS.
Defaults remain 640/S. Set `PLATE_DETECTOR_SIZE=512` to reduce detector activation
memory and/or `PLATE_OCR_VARIANT=xs` to use the smaller OCR model. All four variants
are included in the image; only the selected detector and OCR sessions are loaded.

AppSignal instruments FastAPI requests and exceptions when `APPSIGNAL_ACTIVE=true`.
The Render service reports to the existing `weg-li` production app. Set
`APPSIGNAL_PUSH_API_KEY` for the vision service when applying the Render blueprint.
Request parameters are disabled to avoid reporting photo blob keys or URLs.

## API

All requests need `Authorization: Bearer $VISION_TOKEN`. Photos are referenced by
Active Storage blob key, read from `$GCS_BUCKET`; with `ALLOW_URLS=1` (development
only) also by URL. Boxes are `[x1, y1, x2, y2]` in pixels of the EXIF-oriented photo.

`POST /analyze`

```json
{ "photos": [{ "key": "abc123" }, { "key": "def456" }], "faces": true }
```

```json
{
  "plates": [{ "photo": 0, "box": [1739, 2375, 2270, 2565], "text": "RDWN200", "confidence": 0.886 }],
  "faces": [{ "photo": 1, "box": [650, 1025, 741, 1144], "score": 0.905 }],
  "ambiguous": false,
  "candidates": [{ "photo": 0, "box": [1739, 2375, 2270, 2565], "text": "RDWN200", "confidence": 0.886, "crop": "<base64 JPEG>" }]
}
```

`candidates` lists the offender's plate first, then up to two runner-ups, each with a
vehicle crop (the plate plus the car around it, at most 1600 px) for reading plate,
brand and color. A plate seen in more photos wins, then the one that is large and
centered; `ambiguous` means the first two are close, so the caller should break the tie
(e.g. with the whole-photo reading). Without detected plates, `candidates` is empty.

`POST /redact` returns the photo as JPEG with the regions blurred or masked, EXIF kept
and orientation applied:

```json
{ "photo": { "key": "abc123" }, "regions": [[100, 100, 300, 200]], "mode": "blur" }
```

`GET /health` reports whether the models are present.

## Measurements

On 12 MP phone photos, one thread: 0.34 s per photo and 0.84 s per notice including
face detection; peak memory 400 MB (the container runs under a 512 MB limit). Each
instance processes one request at a time; scale with instances.

Plate readings are identical to the evaluated reference pipeline (64 of 64 test plates).
Reading the vehicle crops with Gemini 3.1 Flash Lite gave 94.5 % correct plates, 93.7 %
brands and 77.1 % colors on 291 checked notices, against 85.2 %, 89.3 % and 74.0 % for
whole-photo analysis, at 0.55 instead of 0.88 USD per 1000 notices.

## Development

```sh
uv venv .venv && uv pip install --python .venv/bin/python -r requirements.txt pytest
.venv/bin/python fetch_models.py
.venv/bin/python -m pytest
VISION_TOKEN=dev ALLOW_URLS=1 .venv/bin/uvicorn app:app --reload
```

The model-comparison tests require all four plate-model variants and compare
alternative detector/OCR combinations with the 640/S baseline on the plate fixture.

## Deployment (Render)

The service is the private service `weg-li-vision` in `render.yaml` and deploys on every
push to `master`. One-time setup:

1. Create a random token, e.g. `openssl rand -hex 32`.
2. Apply the blueprint in the Render dashboard. It asks for three values for `weg-li-vision`:
   - `GOOGLE_APPLICATION_CREDENTIALS`: a service account key (the JSON itself) that can
     read the photo bucket. The app's existing key works; a separate key with only
     `roles/storage.objectViewer` on `weg-li-production` is tighter.
   - `VISION_TOKEN`: the token from step 1.
   - `APPSIGNAL_PUSH_API_KEY`: the organization push API key used by the existing `weg-li` AppSignal app.
3. Add to the `weg-li-production` env group, so the workers can reach the service:
   - `VISION_TOKEN`: the same token
   - `VISION_URL`: the service's internal address from its Render page, e.g.
     `http://weg-li-vision:8080`

Without `VISION_URL`, the analyzer keeps using whole-photo analysis.

At about 33,000 notices a month the Starter instance (512 MB) has room to spare: about
0.85 s of CPU and 400 MB peak per notice, one notice at a time.

## Rails integration

`AnalyzerJob` sends the notice's blob keys to `/analyze`, asks Gemini to read the first
candidate's crop (breaking a tie with the whole-photo reading when `ambiguous`), and
falls back to whole-photo analysis when the service is unavailable or finds no plate.
Redaction computes the regions in Rails (all plates except the offender's, plus faces)
from the stored `/analyze` result and stores the JPEG returned by `/redact`.
