"""Convertit les captures de la démo en images WebP légères pour le site (page /demo).

Usage : uv run --no-project --with pillow python deploy/demo-images.py <dossier_app> [<dossier_back_office>]
- dossier_app : captures de l'application (mobile/test_demo/shots, produites par
  flutter test --update-goldens test_demo/demo_capture_test.dart).
- dossier_back_office : captures PNG du back-office (facultatif).
Écrit dans deploy/demo-assets/ (sources de la vidéo, non publiées).
"""
import sys
from pathlib import Path

from PIL import Image

OUT = Path(__file__).resolve().parent / "demo-assets"


def convert(src: Path, width: int, quality: int) -> None:
    img = Image.open(src).convert("RGB")
    height = round(img.height * width / img.width)
    img = img.resize((width, height), Image.LANCZOS)
    dest = OUT / (src.stem + ".webp")
    img.save(dest, "WEBP", quality=quality, method=6)
    print(f"{dest.name}: {width}x{height}, {dest.stat().st_size // 1024} Ko")


def main() -> None:
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    OUT.mkdir(parents=True, exist_ok=True)
    for png in sorted(Path(sys.argv[1]).glob("*.png")):
        convert(png, 360, 80)
    if len(sys.argv) > 2:
        for png in sorted(Path(sys.argv[2]).glob("*.png")):
            convert(png, 1080, 78)


if __name__ == "__main__":
    main()
