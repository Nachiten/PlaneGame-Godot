"""Empaqueta el export de Windows (PlaneGame.exe) en un .zip con compresión intermedia."""

import argparse
import sys
import zipfile
from pathlib import Path


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Genera PlaneGame_v<version>.zip a partir de build/windows/PlaneGame.exe."
    )
    parser.add_argument(
        "version",
        help="Versión del release (ej. 1.1.0 o v1.1.0)",
    )
    parser.add_argument(
        "--compress-level",
        type=int,
        default=5,
        choices=range(1, 10),
        metavar="1..9",
        help="Nivel de compresión Deflate (por defecto: 5, intermedio)",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    version = args.version.lstrip("vV").strip()
    if not version:
        print("Error: la versión no puede estar vacía.", file=sys.stderr)
        return 1

    repo_root = Path(__file__).resolve().parent.parent
    build_dir = repo_root / "build" / "windows"
    exe_path = build_dir / "PlaneGame.exe"

    if not exe_path.is_file():
        print(f"Error: no se encontró el export en {exe_path}", file=sys.stderr)
        return 1

    zip_path = build_dir / f"PlaneGame_v{version}.zip"
    with zipfile.ZipFile(
        zip_path,
        mode="w",
        compression=zipfile.ZIP_DEFLATED,
        compresslevel=args.compress_level,
    ) as zf:
        zf.write(exe_path, arcname=exe_path.name)

    orig_mb = exe_path.stat().st_size / (1024 * 1024)
    comp_mb = zip_path.stat().st_size / (1024 * 1024)
    ratio = (1.0 - comp_mb / orig_mb) * 100.0 if orig_mb > 0 else 0.0
    print(f"Generado: {zip_path}")
    print(f"Tamaño original: {orig_mb:.2f} MB -> Comprimido (nivel {args.compress_level}): {comp_mb:.2f} MB (-{ratio:.1f}%)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
