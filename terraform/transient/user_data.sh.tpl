#!/bin/bash
set -euo pipefail
exec > /var/log/transcription.log 2>&1

echo "=== [$(date)] Iniciando setup ==="

# Instalar uv (HOME explícito para garantir PATH correto quando rodando como root)
export HOME=/root
curl -LsSf https://astral.sh/uv/install.sh | sh
export PATH="/root/.local/bin:$PATH"

# Diretório de trabalho
WORK_DIR="/opt/transcription"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

# Baixar o código do S3
echo "=== [$(date)] Baixando código do S3 ==="
aws s3 cp s3://${bucket_name}/code/transcribe.py .
aws s3 cp s3://${bucket_name}/code/pyproject.toml .
aws s3 cp s3://${bucket_name}/code/uv.lock . 2>/dev/null || true

# Baixar o arquivo de áudio
echo "=== [$(date)] Baixando áudio: ${input_s3_key} ==="
mkdir -p input
aws s3 cp s3://${bucket_name}/${input_s3_key} input/

AUDIO_FILENAME=$(basename "${input_s3_key}")

# Setup do ambiente Python
echo "=== [$(date)] Instalando dependências ==="
uv venv .venv --python 3.11
UV_PROJECT_ENVIRONMENT="$WORK_DIR/.venv" uv sync

# Garantir que CTranslate2 encontre as libs CUDA (AMI usa CUDA 13, CTranslate2 busca .so.12)
CUDA_LIB="/usr/local/cuda-13.0/targets/x86_64-linux/lib"
export LD_LIBRARY_PATH="$CUDA_LIB:$${LD_LIBRARY_PATH:-}"
if [[ ! -f "$CUDA_LIB/libcublas.so.12" ]]; then
  ln -sf "$CUDA_LIB/libcublas.so.13" "$CUDA_LIB/libcublas.so.12"
fi

# Executar transcrição
echo "=== [$(date)] Iniciando transcrição ==="
UV_PROJECT_ENVIRONMENT="$WORK_DIR/.venv" uv run transcribe.py \
  "input/$AUDIO_FILENAME" \
  --output output/ \
  --language ${language} \
  --model ${model} \
  --device cuda \
  --compute-type float16

# Upload da transcrição para o S3
echo "=== [$(date)] Fazendo upload da transcrição ==="
TRANSCRIPT_FILE=$(ls output/*.txt | head -1)
OUTPUT_KEY="output/$(basename "$TRANSCRIPT_FILE")"
aws s3 cp "$TRANSCRIPT_FILE" s3://${bucket_name}/$OUTPUT_KEY

echo "=== [$(date)] Transcrição concluída: s3://${bucket_name}/$OUTPUT_KEY ==="
echo "=== [$(date)] Desligando instância ==="

# Auto-shutdown
shutdown -h now
