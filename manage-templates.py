#!/usr/bin/env python3
"""Manage Word/image templates stored in S3.

Subcommands:
  upload    Push local input/ templates to S3
  download  Pull templates from S3 to input/ (--force to overwrite)
  list      Show templates currently stored in S3
"""

import argparse
import sys
from pathlib import Path

import boto3
import structlog
from botocore.exceptions import ClientError, NoCredentialsError

log = structlog.get_logger()

S3_BUCKET = "voice-transcription-adcond-2026"
S3_PREFIX = "templates"

TEMPLATES: list[tuple[Path, str]] = [
    (Path("input/ata_reuniao.docx"),   f"{S3_PREFIX}/ata_reuniao.docx"),
    (Path("input/resumo_reuniao.docx"), f"{S3_PREFIX}/resumo_reuniao.docx"),
    (Path("input/timbre.png"),          f"{S3_PREFIX}/timbre.png"),
]


def _s3_client():
    return boto3.client("s3")


def cmd_upload(args: argparse.Namespace) -> None:
    s3 = _s3_client()
    uploaded = 0
    for local_path, s3_key in TEMPLATES:
        if not local_path.exists():
            print(f"  ⚠ ausente localmente, pulando: {local_path}")
            continue
        size_kb = local_path.stat().st_size / 1024
        print(f"  Enviando {local_path} → s3://{S3_BUCKET}/{s3_key} ({size_kb:.0f} KB)...")
        s3.upload_file(str(local_path), S3_BUCKET, s3_key)
        print(f"  ✓ {local_path.name}")
        uploaded += 1
    print(f"\n{uploaded}/{len(TEMPLATES)} templates enviados para s3://{S3_BUCKET}/{S3_PREFIX}/")


def cmd_download(args: argparse.Namespace) -> None:
    s3 = _s3_client()
    downloaded = 0
    for local_path, s3_key in TEMPLATES:
        if local_path.exists() and not args.force:
            print(f"  — já existe, pulando: {local_path}  (use --force para sobrescrever)")
            continue
        local_path.parent.mkdir(parents=True, exist_ok=True)
        print(f"  Baixando s3://{S3_BUCKET}/{s3_key} → {local_path}...")
        try:
            s3.download_file(S3_BUCKET, s3_key, str(local_path))
            size_kb = local_path.stat().st_size / 1024
            print(f"  ✓ {local_path.name} ({size_kb:.0f} KB)")
            downloaded += 1
        except ClientError as e:
            code = e.response["Error"]["Code"]
            if code in ("404", "NoSuchKey"):
                print(f"  ✗ não encontrado no S3: {s3_key}", file=sys.stderr)
            else:
                raise
    print(f"\n{downloaded} templates baixados para input/")


def cmd_list(args: argparse.Namespace) -> None:
    s3 = _s3_client()
    response = s3.list_objects_v2(Bucket=S3_BUCKET, Prefix=f"{S3_PREFIX}/")
    objects = response.get("Contents", [])
    if not objects:
        print(f"Nenhum template encontrado em s3://{S3_BUCKET}/{S3_PREFIX}/")
        return
    print(f"Templates em s3://{S3_BUCKET}/{S3_PREFIX}/\n")
    print(f"  {'Nome':<30} {'Tamanho':>10}   Última modificação")
    print(f"  {'-'*30} {'-'*10}   {'-'*20}")
    for obj in objects:
        name = obj["Key"].removeprefix(f"{S3_PREFIX}/")
        if not name:
            continue
        size_kb = obj["Size"] / 1024
        modified = obj["LastModified"].strftime("%Y-%m-%d %H:%M UTC")
        print(f"  {name:<30} {size_kb:>9.0f}K   {modified}")


def _parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Gerencia os templates Word/imagem armazenados no S3.",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=(
            "Exemplos:\n"
            "  uv run manage-templates.py upload\n"
            "  uv run manage-templates.py list\n"
            "  uv run manage-templates.py download --force\n"
        ),
    )
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("upload", help="Envia os templates locais (input/) para o S3")

    dl = sub.add_parser("download", help="Baixa os templates do S3 para input/")
    dl.add_argument(
        "--force",
        action="store_true",
        help="Sobrescreve arquivos locais existentes",
    )

    sub.add_parser("list", help="Lista os templates armazenados no S3")

    return parser.parse_args()


def main() -> None:
    args = _parse_args()
    try:
        if args.command == "upload":
            cmd_upload(args)
        elif args.command == "download":
            cmd_download(args)
        elif args.command == "list":
            cmd_list(args)
    except NoCredentialsError:
        print(
            "Erro: credenciais AWS não encontradas.\n"
            "Configure com: aws configure\n"
            "Ou defina AWS_ACCESS_KEY_ID e AWS_SECRET_ACCESS_KEY.",
            file=sys.stderr,
        )
        sys.exit(1)
    except ClientError as e:
        print(f"Erro S3: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
