#!/usr/bin/env python3
"""
ToneCopy AAE Extractor Tool
---------------------------
Trích xuất dữ liệu chỉnh sửa (.aae / PHAdjustmentData) từ ảnh đã chỉnh tay
trên iPhone và tạo JSON snippet sẵn sàng nạp vào ToneCopy/Resources/Recipes.json.

Ví dụ:
    python3 scripts/extract_aae.py IMG_1234.AAE --name "Tone Biển Chiều" --category warmFilm
    python3 scripts/extract_aae.py IMG_1234.AAE --name "Khử Tím Sân Khấu 2" --category stageFix --append
    python3 scripts/extract_aae.py IMG_1234.AAE --embed-base64 --name "My Tone"
    python3 scripts/extract_aae.py --list
"""

from __future__ import annotations

import argparse
import base64
import json
import plistlib
import re
import shutil
import sys
import zlib
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
RECIPES_JSON = REPO_ROOT / "ToneCopy" / "Resources" / "Recipes.json"
RECIPES_DIR = REPO_ROOT / "ToneCopy" / "Resources" / "Recipes"

VALID_CATEGORIES = [
    "warmFilm",
    "cleanWhite",
    "stageFix",
    "korean",
    "street",
    "blackWhite",
]


def slugify(text: str) -> str:
    slug = re.sub(r"[^a-z0-9]+", "_", text.lower().strip()).strip("_")
    return slug or "custom_recipe"


def clamp_slider(value: Any, unipolar: bool = False) -> int:
    try:
        num = int(round(float(value) * 100.0))
    except (TypeError, ValueError):
        return 0
    low = 0 if unipolar else -100
    return max(low, min(100, num))


def decode_aae(path: Path) -> tuple[bytes, dict[str, Any], dict[str, Any]]:
    raw_bytes = path.read_bytes()
    plist_data = plistlib.loads(raw_bytes)
    adj_blob = plist_data.get("adjustmentData", b"")

    decoded_json: dict[str, Any] = {}
    if isinstance(adj_blob, (bytes, bytearray)) and adj_blob:
        try:
            # Apple AAE adjustmentData uses raw DEFLATE (RFC 1951, no zlib header)
            inflated = zlib.decompress(adj_blob, -zlib.MAX_WBITS)
            decoded_json = json.loads(inflated.decode("utf-8"))
        except Exception:
            try:
                inflated = zlib.decompress(adj_blob)
                decoded_json = json.loads(inflated.decode("utf-8"))
            except Exception as exc:
                print(f"[WARN] Không giải nén được adjustmentData JSON: {exc}", file=sys.stderr)

    return raw_bytes, plist_data, decoded_json


def map_parameters(decoded_json: dict[str, Any]) -> tuple[dict[str, int], str | None, float]:
    params = {
        "exposure": 0,
        "brilliance": 0,
        "highlights": 0,
        "shadows": 0,
        "contrast": 0,
        "brightness": 0,
        "blackPoint": 0,
        "saturation": 0,
        "vibrance": 0,
        "warmth": 0,
        "tint": 0,
        "sharpness": 0,
        "noiseReduction": 0,
        "vignette": 0,
    }
    ci_filter_name: str | None = None
    ci_filter_intensity = 0.0

    for adj in decoded_json.get("adjustments", []):
        ident = str(adj.get("identifier", "")).lower()
        settings = adj.get("settings") or {}

        if ident == "smarttone":
            params["exposure"] = clamp_slider(settings.get("inputExposure", 0))
            params["brilliance"] = clamp_slider(settings.get("inputLocalLight", 0))
            params["highlights"] = clamp_slider(settings.get("inputHighlights", 0))
            params["shadows"] = clamp_slider(settings.get("inputShadows", 0))
            params["contrast"] = clamp_slider(settings.get("inputContrast", 0))
            params["brightness"] = clamp_slider(settings.get("inputBrightness", 0))
            params["blackPoint"] = clamp_slider(settings.get("inputBlack", 0))
        elif ident == "smartcolor":
            params["saturation"] = clamp_slider(settings.get("inputColor", 0))
            params["vibrance"] = clamp_slider(settings.get("inputContrast", 0))
        elif ident == "whitebalance":
            params["warmth"] = clamp_slider(settings.get("inputWarmth", 0))
            params["tint"] = clamp_slider(settings.get("inputTint", 0))
        elif ident == "sharpen":
            params["sharpness"] = clamp_slider(settings.get("inputIntensity", 0), unipolar=True)
        elif ident == "noisereduction":
            params["noiseReduction"] = clamp_slider(settings.get("inputNoiseLevel", 0), unipolar=True)
        elif ident == "vignette":
            params["vignette"] = clamp_slider(settings.get("inputIntensity", 0))
        elif ident == "effect":
            kind = settings.get("kind")
            if isinstance(kind, str) and kind.startswith("CI"):
                ci_filter_name = kind
                ci_filter_intensity = float(settings.get("intensity", 1.0))

    return params, ci_filter_name, ci_filter_intensity


def list_recipes() -> None:
    data = json.loads(RECIPES_JSON.read_text(encoding="utf-8"))
    recipes = data.get("recipes", [])
    print(f"Tổng cộng {len(recipes)} công thức trong {RECIPES_JSON}:")
    for idx, r in enumerate(recipes, 1):
        extra = f" [AAE: {r['adjustmentFile']}]" if r.get("adjustmentFile") else ""
        print(f"  {idx:02d}. [{r['category']}] {r['name']} ({r['id']}){extra}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Trích xuất file .aae của Apple Photos cho ToneCopy.")
    parser.add_argument("aae_file", nargs="?", help="Đường dẫn file .aae / .plist")
    parser.add_argument("--name", default="Công thức từ iPhone", help="Tên hiển thị của công thức")
    parser.add_argument("--subtitle", default="Trích xuất từ Apple Photos (.aae)", help="Mô tả ngắn")
    parser.add_argument("--category", choices=VALID_CATEGORIES, default="warmFilm", help="Danh mục công thức")
    parser.add_argument("--id", dest="recipe_id", help="Mã ID duy nhất (tự sinh từ tên nếu bỏ trống)")
    parser.add_argument("--tag", default="CUSTOM", help="Nhãn nhỏ trên thẻ (vd: HOT, PRO, CUSTOM)")
    parser.add_argument("--sample", choices=["SamplePortrait", "SampleConcert"], default=None, help="Ảnh mẫu Before/After")
    parser.add_argument("--embed-base64", action="store_true", help="Nhúng thẳng Base64 vào Recipes.json thay vì copy file .aae")
    parser.add_argument("--append", action="store_true", help="Tự động copy .aae và thêm thẳng vào ToneCopy/Resources/Recipes.json")
    parser.add_argument("--list", action="store_true", help="Liệt kê toàn bộ công thức hiện có")
    args = parser.parse_args()

    if args.list:
        list_recipes()
        return 0

    if not args.aae_file:
        parser.print_help()
        return 1

    aae_path = Path(args.aae_file).expanduser().resolve()
    if not aae_path.exists():
        print(f"[ERROR] Không tìm thấy file: {aae_path}", file=sys.stderr)
        return 1

    raw_bytes, plist_data, decoded_json = decode_aae(aae_path)
    params, ci_filter_name, ci_filter_intensity = map_parameters(decoded_json)

    print(f"Format: {plist_data.get('adjustmentFormatIdentifier')} v{plist_data.get('adjustmentFormatVersion')}")
    print(f"Editor: {plist_data.get('adjustmentEditorBundleID')}")
    print(f"Raw size: {len(raw_bytes)} bytes")

    recipe_id = args.recipe_id or slugify(args.name)
    sample_image = args.sample or ("SampleConcert" if args.category == "stageFix" else "SamplePortrait")

    entry: dict[str, Any] = {
        "id": recipe_id,
        "name": args.name,
        "subtitle": args.subtitle,
        "category": args.category,
        "tag": args.tag,
        "sampleImage": sample_image,
        "accentHex": "#E8C382",
        "notes": "Công thức trích xuất từ file .aae gốc của Apple Photos.",
        "ciFilterName": ci_filter_name,
        "ciFilterIntensity": ci_filter_intensity,
        "parameters": params,
    }

    if args.embed_base64:
        entry["customAdjustmentDataBase64"] = base64.b64encode(raw_bytes).decode("ascii")
    else:
        dest_name = f"{recipe_id}.aae"
        entry["adjustmentFile"] = dest_name
        if args.append:
            RECIPES_DIR.mkdir(parents=True, exist_ok=True)
            shutil.copy2(aae_path, RECIPES_DIR / dest_name)
            print(f"[OK] Đã copy file AAE vào {RECIPES_DIR / dest_name}")

    if args.append:
        catalog = json.loads(RECIPES_JSON.read_text(encoding="utf-8"))
        recipes = catalog.get("recipes", [])
        recipes = [r for r in recipes if r.get("id") != recipe_id]
        recipes.insert(0, entry)
        catalog["recipes"] = recipes
        RECIPES_JSON.write_text(json.dumps(catalog, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"[OK] Đã thêm '{args.name}' vào {RECIPES_JSON} (tổng {len(recipes)} công thức).")
    else:
        print("\n--- JSON Snippet cho ToneCopy/Resources/Recipes.json ---")
        print(json.dumps(entry, ensure_ascii=False, indent=2))

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
