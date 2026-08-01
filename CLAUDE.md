# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

CLI script that receives an audio file and produces a `.txt` transcription using `faster-whisper` (optimized Whisper implementation via CTranslate2).

## Environment Setup

> **WSL note:** Project lives on a Windows filesystem (`/mnt/s/`) which does not support symlinks.
> The `.venv` is stored on the Linux filesystem at `~/.venvs/voice-transcription` (configured in `uv.toml`).

```bash
# First time setup
uv venv ~/.venvs/voice-transcription --python 3.11
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv sync

# Adding dependencies
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv add <package>

# Running the script
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run transcribe.py <audio_file>
```

## Directory Structure

```
input/
  audio/      ← audio files for transcription (.m4a, .mp3, .wav, etc.)
  context/    ← optional context documents per meeting (PDF, .txt, .md)
images/       ← static assets shared across meetings (timbre.png)
templates/    ← text examples used as few-shot context for the AI
  ata_exemplo.txt
  resumo_exemplo.txt
output/       ← generated .txt transcripts and .docx documents
```

## Running

```bash
# Transcription
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run transcribe.py input/audio/<file>.m4a [--output <file>] [--language pt] [--model small]
```

Audio files go in the `input/audio/` folder. Transcriptions are saved to `output/` by default (created if absent).

## Models

| Model | VRAM | Notes |
|-------|------|-------|
| tiny / base | ~1 GB | Fast, lower accuracy |
| small | ~2 GB | Good balance |
| **medium** | ~5 GB | **Default** — very good quality |
| large-v3 | ~10 GB | Best accuracy — recommended for AWS GPU |

## Supported Audio Formats

`mp3`, `mp4`, `wav`, `m4a`, `ogg`, `flac`, `webm`, `mkv`

## Hardware & Performance

### Local (development)
- User hardware: **Ryzen 5 5600X** CPU + **Radeon RX 6650 XT** GPU
- `faster-whisper` uses CTranslate2 which only supports CUDA (NVIDIA). The AMD GPU is **not used**.
- All processing runs on CPU with `device="cpu"` and `compute_type="int8"`.
- Expected throughput: ~1x–2x real-time on CPU with `small` model (2h audio → 40–60 min).

### AWS (production / large files)
- Recommended instance: `g4dn.xlarge` (NVIDIA T4, 16 GB VRAM, ~$0.53/h) or `g5.xlarge` (A10G, ~$1.00/h)
- With GPU: `device="cuda"`, `compute_type="float16"`
- Expected throughput: 2h audio transcribed in ~5–10 min with `large-v3`
- Use **spot instances** for up to 70% cost reduction
- Every feature must ship with a multi-stage `Dockerfile` optimized for GPU inference

### Why not AMD GPU locally?
CTranslate2 (the backend of faster-whisper) has no ROCm support. Alternatives explored:
- `whisper.cpp` with HIP backend — works with RDNA2 GPUs but requires compiling from source and ROCm drivers (unstable in WSL)
- `openai-whisper` + PyTorch ROCm — uses AMD GPU but slower than faster-whisper even with GPU

Decision: use CPU locally, GPU on AWS for production workloads.

## Quality Tuning

Key parameters that affect transcription quality (in order of impact):

| Parameter | Default | Notes |
|---|---|---|
| `model` | `medium` | `large-v3` para AWS com GPU |
| `beam_size` | `10` | Aumentar reduz velocidade mas melhora qualidade |
| `vad_filter` | `True` | Filtra silêncio/ruído — essencial para reuniões |
| `language` | auto-detect | Passar `pt` explícito é mais rápido e preciso |

`vad_filter=True` is especially useful for meeting recordings with multiple speakers and background noise.

## Linting

```bash
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run ruff check transcribe.py
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run ruff format transcribe.py
```

## Code Architecture

`transcribe.py` is a single-file CLI. The flow is:

1. `parse_args()` → `argparse.Namespace`
2. `resolve_compute_type()` — infers `float16` for CUDA, `int8` for CPU if not explicitly set
3. `TranscriptionConfig` (Pydantic) — validates audio file existence, format, and model name
4. `transcribe()`:
   - Uses `ffprobe` (optional) to get audio duration for the progress bar
   - Branches on `device`: CUDA uses `BatchedInferencePipeline` (batch_size=16), CPU uses standard `model.transcribe()`
   - Writes output as `[start -> end] text` per segment, streamed — no full transcript held in memory
5. Output saved to `output/<stem>.txt` by default

## AWS Deployment

Two Terraform modules under `terraform/`:

- `terraform/permanent/` — IAM role, S3 bucket, instance profile (run once)
- `terraform/transient/` — ephemeral EC2 (g4dn.xlarge spot) that downloads code + audio from S3, transcribes, uploads result, then self-terminates

### Full automated flow (recommended)

```bash
./transcribe.sh input/audio/<file>.m4a [--language pt] [--model large-v3]
```

This script handles: S3 upload → `terraform apply` → polling until instance terminates → S3 download → `terraform destroy`.

### Manual flow

```bash
# 1. Upload code and audio
aws s3 cp transcribe.py s3://<bucket>/code/
aws s3 cp pyproject.toml s3://<bucket>/code/
aws s3 cp uv.lock s3://<bucket>/code/
aws s3 cp input/audio/<file>.m4a s3://<bucket>/input/

# 2. Apply terraform (edit terraform/transient/terraform.tfvars first)
cd terraform/transient && terraform apply -auto-approve

# 3. Monitor
aws ssm start-session --target <instance-id> --region us-east-1
# inside: sudo tail -f /var/log/transcription.log

# 4. Check result
aws s3 ls s3://<bucket>/output/
```

> **SSM plugin (WSL):** install once with:
> ```bash
> curl "https://s3.amazonaws.com/session-manager-downloads/plugin/latest/ubuntu_64bit/session-manager-plugin.deb" -o /tmp/ssm-plugin.deb
> sudo dpkg -i /tmp/ssm-plugin.deb
> ```
>
> **SSM requirement:** the EC2 role must have `AmazonSSMManagedInstanceCore` attached (quota code for spot G instances: `L-3819A6DF`).
>
> **SSM sessions run as `ssm-user`** — use `sudo su -` to become root before reading logs or running commands.
>
> **CUDA version:** the Deep Learning AMI ships CUDA 13, but CTranslate2 expects `libcublas.so.12`. The `user_data.sh.tpl` creates a symlink automatically. If running manually in an SSM session:
> ```bash
> CUDA_LIB="/usr/local/cuda-13.0/targets/x86_64-linux/lib"
> ln -sf "$CUDA_LIB/libcublas.so.13" "$CUDA_LIB/libcublas.so.12"
> export LD_LIBRARY_PATH="$CUDA_LIB:$LD_LIBRARY_PATH"
> ```
>
> **user_data note:** the script sets `HOME=/root` explicitly so `uv` is found in PATH when running as root via cloud-init.

## Current State (April 2026)

### Infrastructure
- `terraform/permanent/` já foi aplicado — IAM role (`voice-transcription-ec2-role`), S3 bucket (`voice-transcription-adcond-2026`) e instance profile existem na conta AWS (`us-east-1`)
- A role tem as policies necessárias para EC2 acessar S3 e SSM (`AmazonSSMManagedInstanceCore` já anexada)
- Cota on-demand para instâncias G aprovada: **4 vCPUs** (suficiente para `g4dn.xlarge`)
- Cota spot para instâncias G: **pedido de aumento em andamento** (quota code `L-3819A6DF`, de 0 → 4). Enquanto não aprovado, usar `use_spot = false` no `terraform.tfvars`

### Fluxo atual (semi-manual)
O `transcribe.sh` automatiza tudo, mas ainda não foi validado end-to-end. O fluxo manual testado e funcionando é:

1. Arquivos de código e áudio já estão no S3 (`code/` e `input/`) — áudio em `input/audio/`
2. `cd terraform/transient && terraform apply -auto-approve`
3. Conectar via SSM: `aws ssm start-session --target <instance-id> --region us-east-1`
4. `sudo su -` → rodar transcrição manualmente com `LD_LIBRARY_PATH` e symlink CUDA (ver seção AWS Deployment)
5. Fazer upload do resultado: `aws s3 cp output/*.txt s3://voice-transcription-adcond-2026/output/`
6. Baixar localmente: `aws s3 cp s3://voice-transcription-adcond-2026/output/<arquivo>.txt output/`
7. `terraform destroy -auto-approve`

### Por que ainda semi-manual?
O `user_data.sh.tpl` falhou na primeira execução por dois bugs já corrigidos:
- `HOME` não definido para root → `uv` não encontrado no PATH
- AMI usa CUDA 13, CTranslate2 busca `libcublas.so.12` → symlink necessário

Ambos os fixes já estão no `user_data.sh.tpl`. **A próxima execução via `transcribe.sh` deve funcionar de ponta a ponta sem intervenção manual.**

### Performance observada
- Áudio de ~2h (`audio_reuniao.m4a`, 99 MB, m4a) transcrito em ~5 min
- Taxa: ~20x real-time com `large-v3` + `BatchedInferencePipeline` na T4 GPU
- Detecção de idioma: `pt` com probabilidade 1.0

## Pending Features

- [ ] Multi-stage `Dockerfile` for AWS deployment (CUDA base image)

## Code Conventions

- Source code and comments in **English**
- User-facing output (CLI messages, progress bar) in **Portuguese**
- Plain CLI script — no web framework, no database
- Use `argparse` for CLI argument parsing

## Standards & Best Practices

- **Type hints**: mandatory on all functions and method signatures
- **Style**: PEP 8 — enforced via `ruff`
- **Logging**: structured logs using `structlog`; never use bare `print` for diagnostics
- **Validation**: use `pydantic` for any data model or input validation
- **Transcription**: always use `faster-whisper`, never `openai-whisper`
- **Progress**: use `tqdm` for long-running operations with time estimates
- **Docker**: every feature must ship with a multi-stage `Dockerfile` optimized for image size (builder stage for deps, slim runtime stage)
