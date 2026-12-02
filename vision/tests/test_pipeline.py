import io
from pathlib import Path

import pytest
from PIL import Image

import pipeline
from pipeline import Plate

FIXTURE = Path(__file__).parents[2] / "spec/fixtures/files/mercedes.jpg"
models = pytest.mark.skipif(not all(pipeline.model_path(n).exists() for n in pipeline.MODELS), reason="models missing")


def plate(text, photo=0, area=0.01, center_distance=0.1, confidence=0.9):
    return Plate(photo=photo, box=[0, 0, 10, 10], confidence=confidence, text=text, area=area, center_distance=center_distance)


def test_choose_subject_prefers_plate_seen_in_more_photos():
    big = plate("BAB123", area=0.05)
    repeated = [plate("HHXY42", photo=0, area=0.005), plate("HHXY4Z", photo=1, area=0.006)]

    subject = pipeline.choose_subject([big, *repeated])

    assert subject.plate is repeated[1]
    assert not subject.ambiguous
    assert subject.candidates == [repeated[1], big]


def test_choose_subject_flags_close_calls():
    offender = plate("BAB123", area=0.04, center_distance=0.05)
    assert not pipeline.choose_subject([plate("MCD99", area=0.002, center_distance=0.4), offender]).ambiguous
    assert pipeline.choose_subject([plate("MCD99", area=0.03), offender]).ambiguous
    assert pipeline.choose_subject([]) is None


def test_same_plate_allows_two_edits_and_ignores_spacing():
    assert pipeline.same_plate("B AB 123", "BAB128")
    assert not pipeline.same_plate("B AB 123", "HH XY 99")
    assert not pipeline.same_plate("B1", "B1")


def test_suppress_keeps_most_confident_overlapping_box():
    faces = [([0, 0, 100, 100], 0.7), ([5, 5, 105, 105], 0.9), ([300, 300, 340, 340], 0.65)]
    assert pipeline.suppress(faces) == [([5, 5, 105, 105], 0.9), ([300, 300, 340, 340], 0.65)]


def test_redact_masks_and_keeps_exif():
    data = FIXTURE.read_bytes()

    result = Image.open(io.BytesIO(pipeline.redact(data, [[100, 100, 300, 200]], "mask")))

    assert result.size == Image.open(io.BytesIO(data)).size
    assert max(result.crop((150, 120, 250, 170)).getextrema(), key=lambda e: e[1])[1] < 15
    assert result.getexif().get(0x0110) == Image.open(io.BytesIO(data)).getexif().get(0x0110)  # camera model


def test_redact_blurs_and_rejects_unknown_modes():
    data = FIXTURE.read_bytes()
    box = (1739, 2375, 2270, 2565)
    blurred = Image.open(io.BytesIO(pipeline.redact(data, [list(box)], "blur"))).crop(box).convert("L")
    original = Image.open(io.BytesIO(data)).crop(box).convert("L")

    assert stddev(blurred) < stddev(original) / 2
    with pytest.raises(ValueError):
        pipeline.redact(data, [], "paint")


def stddev(image):
    values = list(image.get_flattened_data())
    mean = sum(values) / len(values)
    return (sum((v - mean) ** 2 for v in values) / len(values)) ** 0.5


@models
def test_detects_and_reads_plate():
    plates = pipeline.detect_plates(pipeline.decode(FIXTURE.read_bytes()), photo=3)

    assert [(p.photo, p.text) for p in plates] == [(3, "RDWN200")]
    assert all(abs(a - b) <= 6 for a, b in zip(plates[0].box, [1739, 2375, 2270, 2565]))


@models
def test_finds_no_faces_on_a_car():
    assert pipeline.detect_faces(pipeline.decode(FIXTURE.read_bytes())) == []
