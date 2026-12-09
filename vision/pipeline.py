"""Plate and face detection, offender choice, vehicle crops and redaction.

Plates: YOLOv9 plate detector (open-image-models) and CCT plate OCR
(fast-plate-ocr), both MIT licensed ONNX models. Faces: YuNet (OpenCV Zoo, MIT).
All boxes are [x1, y1, x2, y2] in pixels of the EXIF-oriented photo.
"""

import io
import math
import os
from dataclasses import dataclass, field
from functools import cache
from pathlib import Path

import cv2
import numpy as np
import onnxruntime as ort
from PIL import Image, ImageDraw, ImageFilter, ImageOps

MODEL_DIR = Path(os.environ.get("MODEL_DIR", Path(__file__).parent / "models"))
MODELS = {
    "plate_detector_640": ("yolo-v9-t-640-license-plates-end2end.onnx",
                           "https://github.com/ankandrew/open-image-models/releases/download/assets/yolo-v9-t-640-license-plates-end2end.onnx",
                           "c3c1026ca7d0585dd88084d68182dd897113712fa734ae1557ca70174440c076"),
    "plate_detector_512": ("yolo-v9-t-512-license-plates-end2end.onnx",
                           "https://github.com/ankandrew/open-image-models/releases/download/assets/yolo-v9-t-512-license-plates-end2end.onnx",
                           "746fdd358ec110418775d7c9d8d07910d48b1a21471f92bf4421f6510d6daade"),
    "plate_ocr_s": ("cct_s_v2_global.onnx",
                    "https://github.com/ankandrew/fast-plate-ocr/releases/download/arg-plates/cct_s_v2_global.onnx",
                    "384bbbd2cea3ef54761d3df70822ef3a349ee1a112aeafddbe0e3ba06bc6e47b"),
    "plate_ocr_xs": ("cct_xs_v2_global.onnx",
                     "https://github.com/ankandrew/fast-plate-ocr/releases/download/arg-plates/cct_xs_v2_global.onnx",
                     "8031afb5fdc6b4d80462c9d542f1284ebd2cfddf5dbacd62609848d7e2855f44"),
    "face_detector": ("face_detection_yunet_2026may.onnx",
                      "https://media.githubusercontent.com/media/opencv/opencv_zoo/main/models/face_detection_yunet/face_detection_yunet_2026may.onnx",
                      "ebafce4e3c118d6554634be5c27ab333b4c047a9a8c3faf1d7cf93101c22f0f0"),
}

DETECTOR_SIZES = {512: "plate_detector_512", 640: "plate_detector_640"}
OCR_VARIANTS = {"s": "plate_ocr_s", "xs": "plate_ocr_xs"}


def select_model_variants(detector_size=None, ocr_variant=None):
    detector_size = str(detector_size if detector_size is not None else os.environ.get("PLATE_DETECTOR_SIZE", "640"))
    ocr_variant = ocr_variant if ocr_variant is not None else os.environ.get("PLATE_OCR_VARIANT", "s")
    try:
        detector_model = DETECTOR_SIZES[int(detector_size)]
    except (ValueError, KeyError):
        raise ValueError("PLATE_DETECTOR_SIZE must be 512 or 640") from None
    try:
        ocr_model = OCR_VARIANTS[ocr_variant]
    except KeyError:
        raise ValueError("PLATE_OCR_VARIANT must be 's' or 'xs'") from None
    return int(detector_size), detector_model, ocr_model


DETECTOR_SIZE, PLATE_DETECTOR_MODEL, PLATE_OCR_MODEL = select_model_variants()
DETECTOR_THRESHOLD = 0.4
OCR_ALPHABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_"
# A plate seen in more photos wins; otherwise the best layout score must beat the
# runner-up by this factor, or the choice is ambiguous.
AMBIGUITY_RATIO = 2.0
# Local OCR readings within this edit distance count as the same plate.
SAME_PLATE_DISTANCE = 2
# YuNet finds faces of about 10 to 300 pixels, so photos are searched at two sizes.
FACE_SIZES = (640, 1600)
# Lower than YuNet's usual 0.9: hiding a poster face is cheaper than missing a person.
FACE_THRESHOLD = 0.6
# Redacted regions grow by this share of their size, so edges are covered too.
REDACTION_MARGIN = 0.15


@dataclass
class Plate:
    photo: int
    box: list[int]
    confidence: float
    text: str
    area: float
    center_distance: float

    @property
    def score(self):
        # Offenders are photographed large and centered.
        return math.sqrt(self.area) * (1 - self.center_distance) * min(self.confidence / 0.5, 1)


@dataclass
class Subject:
    plate: Plate
    ambiguous: bool
    candidates: list[Plate] = field(default_factory=list)


def model_path(name):
    return MODEL_DIR / MODELS[name][0]


def active_model_names():
    return PLATE_DETECTOR_MODEL, PLATE_OCR_MODEL, "face_detector"


@cache
def session(name):
    options = ort.SessionOptions()
    # Lower peak memory at a small speed cost; the service runs one request at a time.
    options.enable_cpu_mem_arena = False
    options.intra_op_num_threads = int(os.environ.get("ORT_THREADS", "1"))
    return ort.InferenceSession(str(model_path(name)), options, providers=["CPUExecutionProvider"])


@cache
def face_detector():
    return cv2.FaceDetectorYN.create(str(model_path("face_detector")), "", (320, 320), FACE_THRESHOLD, 0.3, 5000)


def decode(data):
    """BGR image with EXIF orientation applied."""
    image = cv2.imdecode(np.frombuffer(data, np.uint8), cv2.IMREAD_COLOR)
    if image is None:
        raise ValueError("unreadable image")
    return image


def edit_distance(a, b):
    previous = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        current = [i]
        for j, cb in enumerate(b, 1):
            current.append(min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (ca != cb)))
        previous = current
    return previous[-1]


def compact(text):
    return "".join(c for c in (text or "").upper() if c.isalnum())


def same_plate(text, other):
    text = compact(text)
    return len(text) >= 4 and edit_distance(text, compact(other)) <= SAME_PLATE_DISTANCE


def detect_plates(image, photo=0, *, detector_size=None, ocr_variant=None):
    detector_size, detector_model, ocr_model = select_model_variants(detector_size, ocr_variant)
    height, width = image.shape[:2]
    ratio = min(detector_size / height, detector_size / width)
    resized = cv2.resize(image, (round(width * ratio), round(height * ratio)), interpolation=cv2.INTER_LINEAR)
    pad_x = (detector_size - resized.shape[1]) / 2
    pad_y = (detector_size - resized.shape[0]) / 2
    letterboxed = cv2.copyMakeBorder(resized, round(pad_y - 0.1), round(pad_y + 0.1), round(pad_x - 0.1), round(pad_x + 0.1),
                                     cv2.BORDER_CONSTANT, value=(114, 114, 114))
    tensor = letterboxed[:, :, ::-1].transpose(2, 0, 1)[None].astype(np.float32) / 255.0
    rows = session(detector_model).run(None, {"images": tensor})[0]

    boxes = []
    for _, x1, y1, x2, y2, _, score in rows:
        if score < DETECTOR_THRESHOLD:
            continue
        box = [int(np.clip((x1 - pad_x) / ratio, 0, width)), int(np.clip((y1 - pad_y) / ratio, 0, height)),
               int(np.clip((x2 - pad_x) / ratio, 0, width)), int(np.clip((y2 - pad_y) / ratio, 0, height))]
        if box[2] > box[0] and box[3] > box[1]:
            boxes.append((box, float(score)))
    texts = read_plates(image, [box for box, _ in boxes], model_name=ocr_model)

    plates = []
    for (box, score), text in zip(boxes, texts):
        x1, y1, x2, y2 = box
        plates.append(Plate(photo=photo, box=box, confidence=score, text=text,
                            area=(x2 - x1) * (y2 - y1) / (width * height),
                            center_distance=math.hypot((x1 + x2) / 2 / width - 0.5, (y1 + y2) / 2 / height - 0.5)))
    return plates


def read_plates(image, boxes, *, model_name=None):
    if not boxes:
        return []
    crops = [cv2.resize(image[y1:y2, x1:x2], (128, 64), interpolation=cv2.INTER_LINEAR)[:, :, ::-1] for x1, y1, x2, y2 in boxes]
    probabilities = session(model_name or PLATE_OCR_MODEL).run(["plate"], {"input": np.stack(crops).astype(np.uint8)})[0]
    return ["".join(OCR_ALPHABET[i] for i in slots.argmax(axis=-1)).rstrip("_") for slots in probabilities]


def choose_subject(plates):
    """Group plates across photos by local reading; the plate seen in more photos wins, then the layout score."""
    groups = []
    for plate in plates:
        group = next((g for g in groups if same_plate(plate.text, g["text"])), None)
        if group is None:
            group = {"text": plate.text, "plates": []}
            groups.append(group)
        group["plates"].append(plate)
    if not groups:
        return None
    ranked = []
    for group in groups:
        best = max(group["plates"], key=lambda p: p.score)
        photos = len({p.photo for p in group["plates"]})
        ranked.append((photos + best.score, photos, best))
    ranked.sort(key=lambda r: -r[0])
    top, second = ranked[0], ranked[1] if len(ranked) > 1 else None
    ambiguous = bool(second and top[1] == second[1] and top[2].score < second[2].score * AMBIGUITY_RATIO)
    return Subject(plate=top[2], ambiguous=ambiguous, candidates=[r[2] for r in ranked])


def vehicle_crop(image, box, max_side=1600):
    """JPEG of the plate and the car body around it: 1.5 plate widths left and right, 2 above, half below.

    Gemini bills a fixed token budget per image, so larger crops add nothing; at this size
    the plate is still about a quarter of the crop's width.
    """
    height, width = image.shape[:2]
    x1, y1, x2, y2 = box
    plate_width = x2 - x1
    crop = image[max(y1 - 2 * plate_width, 0):min(y2 + plate_width // 2, height),
                 max(x1 - int(1.5 * plate_width), 0):min(x2 + int(1.5 * plate_width), width)]
    scale = max_side / max(crop.shape[:2])
    if scale < 1:
        crop = cv2.resize(crop, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA)
    return cv2.imencode(".jpg", crop, [cv2.IMWRITE_JPEG_QUALITY, 90])[1].tobytes()


def detect_faces(image):
    height, width = image.shape[:2]
    faces = []
    for size in FACE_SIZES:
        scale = min(size / max(width, height), 1.0)
        resized = cv2.resize(image, (round(width * scale), round(height * scale)), interpolation=cv2.INTER_AREA)
        detector = face_detector()
        detector.setInputSize((resized.shape[1], resized.shape[0]))
        _, found = detector.detect(resized)
        for face in found if found is not None else []:
            x, y, w, h = (float(v) / scale for v in face[:4])
            faces.append(([max(int(x), 0), max(int(y), 0), min(int(x + w), width), min(int(y + h), height)], float(face[14])))
    return suppress(faces)


def suppress(faces, overlap_limit=0.3):
    kept = []
    for box, score in sorted(faces, key=lambda f: -f[1]):
        if all(overlap(box, other) <= overlap_limit for other, _ in kept):
            kept.append((box, score))
    return kept


def overlap(box, other):
    w = max(min(box[2], other[2]) - max(box[0], other[0]), 0)
    h = max(min(box[3], other[3]) - max(box[1], other[1]), 0)
    intersection = w * h
    union = (box[2] - box[0]) * (box[3] - box[1]) + (other[2] - other[0]) * (other[3] - other[1]) - intersection
    return intersection / union if union > 0 else 0.0


def redact(data, regions, mode):
    """JPEG with the regions blurred or masked in black; EXIF is kept, orientation applied."""
    if mode not in ("blur", "mask"):
        raise ValueError(f"unknown redaction mode {mode}")
    original = Image.open(io.BytesIO(data))
    exif = original.getexif()
    image = ImageOps.exif_transpose(original).convert("RGB")
    exif[0x0112] = 1  # orientation is applied to the pixels now
    draw = ImageDraw.Draw(image)
    for x1, y1, x2, y2 in (grow(box, image.width, image.height) for box in regions):
        if mode == "mask":
            draw.rectangle((x1, y1, x2, y2), fill="black")
        else:
            region = image.crop((x1, y1, x2, y2))
            # Strong enough that plates and faces cannot be recovered at this size.
            image.paste(region.filter(ImageFilter.GaussianBlur(max(max(x2 - x1, y2 - y1) / 6, 8))), (x1, y1))
    output = io.BytesIO()
    image.save(output, "JPEG", quality=92, exif=exif.tobytes())
    return output.getvalue()


def grow(box, width, height):
    x1, y1, x2, y2 = box
    pad_x = round((x2 - x1) * REDACTION_MARGIN)
    pad_y = round((y2 - y1) * REDACTION_MARGIN)
    return [max(x1 - pad_x, 0), max(y1 - pad_y, 0), min(x2 + pad_x, width), min(y2 + pad_y, height)]
