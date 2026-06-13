#!/usr/bin/env python3
"""Multipart S3 upload with progress bar and standardized file naming."""

import argparse
import re
import sys
from datetime import date
from pathlib import Path

import boto3
import structlog
from boto3.s3.transfer import TransferConfig
from tqdm import tqdm

log = structlog.get_logger()

MB = 1024 * 1024


def normalize_description(description: str) -> str:
    """Normalize a description to kebab-case safe for filenames."""
    result = description.lower()
    result = re.sub(r"[^a-z0-9]+", "-", result)
    result = re.sub(r"-+", "-", result)
    return result.strip("-")


def make_filename(description: str, file_date: date, tipo: str, ext: str) -> str:
    """Return a standardized filename: YYYYMMDD-<description>-<tipo>.<ext>."""
    normalized = normalize_description(description)
    date_str = file_date.strftime("%Y%m%d")
    return f"{date_str}-{normalized}-{tipo}.{ext.lstrip('.')}"


def make_s3_key(prefix: str, description: str, file_date: date, ext: str) -> str:
    """Return an S3 key like: <prefix>/YYYYMMDD-<description>.<ext> (no tipo suffix for audio)."""
    normalized = normalize_description(description)
    date_str = file_date.strftime("%Y%m%d")
    return f"{prefix}/{date_str}-{normalized}.{ext.lstrip('.')}"


class _ProgressCallback:
    def __init__(self, file_size: int, filename: str) -> None:
        self._bar = tqdm(
            total=file_size,
            unit="B",
            unit_scale=True,
            unit_divisor=1024,
            desc=f"  Upload {filename}",
            ncols=80,
        )

    def __call__(self, bytes_transferred: int) -> None:
        self._bar.update(bytes_transferred)

    def close(self) -> None:
        self._bar.close()


def upload_file(file_path: Path, bucket: str, key: str) -> None:
    """Upload a file to S3 using multipart transfer with a progress bar."""
    file_size = file_path.stat().st_size
    config = TransferConfig(
        multipart_threshold=8 * MB,
        multipart_chunksize=8 * MB,
        max_concurrency=10,
        use_threads=True,
    )
    callback = _ProgressCallback(file_size, file_path.name)
    s3 = boto3.client("s3")
    try:
        s3.upload_file(
            str(file_path),
            bucket,
            key,
            Config=config,
            Callback=callback,
        )
    finally:
        callback.close()
    log.info("upload_complete", bucket=bucket, key=key, size_mb=round(file_size / MB, 1))


def _parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Multipart S3 upload with progress bar.",
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument("--file", required=True, type=Path, help="Local file to upload")
    parser.add_argument("--bucket", required=True, help="S3 bucket name")
    parser.add_argument("--key", required=True, help="S3 object key (full path in bucket)")
    return parser.parse_args()


def main() -> None:
    args = _parse_args()
    if not args.file.exists():
        print(f"Erro: arquivo não encontrado: {args.file}", file=sys.stderr)
        sys.exit(1)
    upload_file(args.file, args.bucket, args.key)


if __name__ == "__main__":
    main()
