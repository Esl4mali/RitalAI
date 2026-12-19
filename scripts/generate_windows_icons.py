#!/usr/bin/env python3
"""Generate Windows PNG & ICO icons from scripts/generate_icon.swift using stdlib only."""
import pathlib
import shutil
import struct
import subprocess
import tempfile


def build_ico(png_blobs: list[tuple[int, bytes]], out_path: pathlib.Path) -> None:
    count = len(png_blobs)
    header = struct.pack("<HHH", 0, 1, count)
    offset = 6 + 16 * count
    entries = []
    for size, blob in png_blobs:
        w = 0 if size >= 256 else size
        h = 0 if size >= 256 else size
        entries.append(struct.pack("<BBBBHHII", w, h, 0, 0, 1, 32, len(blob), offset))
        offset += len(blob)
    out_path.write_bytes(header + b"".join(entries) + b"".join(b for _, b in png_blobs))


def main() -> None:
    root = pathlib.Path(__file__).resolve().parent.parent
    icons_dir = root / "windows" / "src-tauri" / "icons"
    icons_dir.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = pathlib.Path(tmp)
        subprocess.run(
            ["swift", str(root / "scripts" / "generate_icon.swift"), str(tmp_path)],
            check=True,
        )
        shutil.copy2(tmp_path / "icon_32x32.png", icons_dir / "32x32.png")
        shutil.copy2(tmp_path / "icon_128x128.png", icons_dir / "128x128.png")
        shutil.copy2(tmp_path / "icon_128x128@2x.png", icons_dir / "128x128@2x.png")
        shutil.copy2(tmp_path / "icon_512x512.png", icons_dir / "icon.png")

        ico_sources = [
            (16, (tmp_path / "icon_16x16.png").read_bytes()),
            (32, (tmp_path / "icon_32x32.png").read_bytes()),
            (48, (tmp_path / "icon_32x32@2x.png").read_bytes()),
            (256, (tmp_path / "icon_128x128@2x.png").read_bytes()),
        ]
        # Note: icon_32x32@2x.png is 64px; label it accurately as 64 in ICO header
        ico_sources[2] = (64, ico_sources[2][1])
        build_ico(ico_sources, icons_dir / "icon.ico")

    print(f"Generated Windows icons in {icons_dir}")
    for p in sorted(icons_dir.iterdir()):
        print(f"  {p.name}: {p.stat().st_size} bytes")


if __name__ == "__main__":
    main()
