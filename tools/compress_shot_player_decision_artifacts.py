#!/usr/bin/env python3
"""Losslessly gzip the two large shot-decision artifacts after all replays finish."""
from __future__ import annotations

import argparse
import csv
import gzip
import hashlib
import shutil
import tempfile
from pathlib import Path


def sha256_stream(stream) -> str:
    digest = hashlib.sha256()
    while True:
        block = stream.read(1024 * 1024)
        if not block:
            break
        digest.update(block)
    return digest.hexdigest()


def count_records(path: Path, kind: str, compressed: bool = False) -> tuple[int, str]:
    opener = gzip.open if compressed else open
    if kind == "jsonl":
        count = 0
        with opener(path, "rt", encoding="utf-8", newline="") as stream:
            for line in stream:
                if line.strip():
                    count += 1
        return count, ""
    with opener(path, "rt", encoding="utf-8-sig", newline="") as stream:
        reader = csv.reader(stream)
        header = next(reader, None)
        if not header:
            raise ValueError(f"{path}: CSV header is missing")
        return sum(1 for _ in reader), ",".join(header)


def compress_one(source: Path, kind: str, remove_source: bool = True) -> dict:
    if not source.is_file():
        raise FileNotFoundError(source)
    target = Path(str(source) + ".gz")
    with source.open("rb") as source_stream:
        source_hash = sha256_stream(source_stream)
    source_rows, source_header = count_records(source, kind)
    with source.open("rb") as src, target.open("wb") as raw_target:
        with gzip.GzipFile(fileobj=raw_target, mode="wb", compresslevel=9, mtime=0) as gz:
            shutil.copyfileobj(src, gz, length=1024 * 1024)
    with gzip.open(target, "rb") as restored:
        restored_hash = sha256_stream(restored)
    target_rows, target_header = count_records(target, kind, compressed=True)
    if source_hash != restored_hash:
        target.unlink(missing_ok=True)
        raise ValueError(f"{source}: decompressed SHA-256 differs from original")
    if source_rows != target_rows or source_header != target_header:
        target.unlink(missing_ok=True)
        raise ValueError(f"{source}: row count or CSV header changed during compression")
    original_size = source.stat().st_size
    compressed_size = target.stat().st_size
    if remove_source:
        source.unlink()
    saved_pct = 100.0 * (1.0 - compressed_size / max(1, original_size))
    return {
        "source": str(source), "compressed": str(target),
        "original_bytes": original_size, "compressed_bytes": compressed_size,
        "saved_pct": saved_pct, "rows": source_rows,
        "sha256": source_hash, "verified": True,
    }


def self_test() -> int:
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        jsonl = root / "sample.jsonl"
        jsonl.write_text('{"id":1}\n{"id":2}\n', encoding="utf-8")
        csv_path = root / "sample.csv"
        csv_path.write_text("id,outcome\n1,SHOOT\n2,HOLD\n", encoding="utf-8")
        a = compress_one(jsonl, "jsonl")
        b = compress_one(csv_path, "csv")
        assert a["verified"] and a["rows"] == 2 and not jsonl.exists()
        assert b["verified"] and b["rows"] == 2 and not csv_path.exists()
        print("[PASS] gzip round-trip SHA-256, row count, CSV header and source cleanup")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--inputs", default="Log/shot_player_decision_inputs.jsonl")
    parser.add_argument("--opportunities", default="Log/shot_player_decision_opportunities.csv")
    parser.add_argument("--keep-original", action="store_true",
                        help="retain uncompressed source after successful verification")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    try:
        for path, kind in ((Path(args.inputs), "jsonl"),
                           (Path(args.opportunities), "csv")):
            result = compress_one(path, kind, remove_source=not args.keep_original)
            print(
                f"[PASS] COMPRESSED={result['compressed']} "
                f"ORIGINAL_BYTES={result['original_bytes']} "
                f"GZIP_BYTES={result['compressed_bytes']} "
                f"SAVED_PCT={result['saved_pct']:.2f}% ROWS={result['rows']}"
            )
            print(f"[PASS] SHA256={result['sha256']} ROUND_TRIP=EXACT")
        print("[INFO] SOURCE_FILES_REMOVED=YES" if not args.keep_original
              else "[INFO] SOURCE_FILES_REMOVED=NO")
        return 0
    except (OSError, ValueError, StopIteration) as exc:
        print(f"[FAIL] {exc}")
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
