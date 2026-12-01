# weg.li vision service

Finds license plates and faces in evidence photos, picks the offender's plate and
returns a crop of that vehicle, and blurs or masks regions. It runs outside the Rails
workers, which do not have the memory for the models; Rails keeps the Gemini calls,
the decisions and storage.

Models (ONNX, MIT licensed, fetched with checksums at build time):

- plate detector: YOLOv9 from [open-image-models](https://github.com/ankandrew/open-image-models)
- plate OCR: CCT from [fast-plate-ocr](https://github.com/ankandrew/fast-plate-ocr)
- faces: [YuNet](https://github.com/opencv/opencv_zoo/tree/main/models/face_detection_yunet), via OpenCV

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

## Deployment (Cloud Run)

The service account needs read access to the photo bucket (`roles/storage.objectViewer`).

```sh
gcloud run deploy weg-li-vision --source vision --project weg-li --region europe-west3 \
  --memory 1Gi --cpu 1 --concurrency 1 --min-instances 0 --max-instances 4 \
  --set-env-vars GCS_BUCKET=weg-li-production --set-secrets VISION_TOKEN=vision-token:latest
```

At about 33,000 notices a month this needs roughly 28,000 vCPU seconds, within Cloud
Run's free tier. The image also runs as-is on Render or other container hosts.

## Rails integration

`AnalyzerJob` sends the notice's blob keys to `/analyze`, asks Gemini to read the first
candidate's crop (breaking a tie with the whole-photo reading when `ambiguous`), and
falls back to whole-photo analysis when the service is unavailable or finds no plate.
Redaction computes the regions in Rails (all plates except the offender's, plus faces)
from the stored `/analyze` result and stores the JPEG returned by `/redact`.
