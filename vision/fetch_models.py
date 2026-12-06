"""Downloads the ONNX models into MODEL_DIR and checks their SHA-256."""

import hashlib
import urllib.request

from pipeline import MODEL_DIR, MODELS

MODEL_DIR.mkdir(parents=True, exist_ok=True)
for name, url, sha256 in MODELS.values():
    path = MODEL_DIR / name
    if path.exists() and hashlib.sha256(path.read_bytes()).hexdigest() == sha256:
        continue
    data = urllib.request.urlopen(url, timeout=120).read()
    digest = hashlib.sha256(data).hexdigest()
    if digest != sha256:
        raise SystemExit(f"checksum mismatch for {url}: {digest}")
    path.write_bytes(data)
    print(f"downloaded {name}")
