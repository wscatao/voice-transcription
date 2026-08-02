#!/bin/bash
set -euo pipefail
exec > /var/log/transcription.log 2>&1

echo "=== [$(date)] Iniciando setup ==="

FILE_PREFIX="${file_prefix}"
BUCKET="${bucket_name}"
STATUS_KEY="status/$FILE_PREFIX.json"

# Instalar uv (HOME explícito para garantir PATH correto quando rodando como root)
export HOME=/root
curl -LsSf https://astral.sh/uv/install.sh | sh
export PATH="/root/.local/bin:$PATH"

# Diretório de trabalho
WORK_DIR="/opt/transcription"
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

# ─────────────────────────────────────────────
# Status: starting
# ─────────────────────────────────────────────
write_status() {
  local json="$1"
  echo "$json" > /tmp/status.json
  aws s3 cp /tmp/status.json "s3://$BUCKET/$STATUS_KEY" --quiet 2>/dev/null || true
}

write_status '{"phase":"starting","file_prefix":"'"$FILE_PREFIX"'"}'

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

# Garantir que CTranslate2 encontre as libs CUDA (AMI usa CUDA 13.x, CTranslate2 busca .so.12)
CUDA_LIB=$(dirname $(find /usr/local/cuda*/targets/x86_64-linux/lib/libcublas.so.13* 2>/dev/null | head -n 1))
if [[ -n "$CUDA_LIB" ]]; then
  export LD_LIBRARY_PATH="$CUDA_LIB:$${LD_LIBRARY_PATH:-}"
  CUBLAS_SO13=$(find "$CUDA_LIB" -name "libcublas.so.13*" 2>/dev/null | head -n 1)
  if [[ -n "$CUBLAS_SO13" && ! -f "$CUDA_LIB/libcublas.so.12" ]]; then
    ln -sf "$CUBLAS_SO13" "$CUDA_LIB/libcublas.so.12"
  fi
fi

# Duração do áudio (para cálculo de progresso)
AUDIO_DURATION_SEC=0
if command -v ffprobe &>/dev/null; then
  AUDIO_DURATION_SEC=$(ffprobe -v error -show_entries format=duration \
    -of default=noprint_wrappers=1:nokey=1 "input/$AUDIO_FILENAME" 2>/dev/null | cut -d. -f1 || echo 0)
fi

write_status '{"phase":"transcribing","progress_pct":0,"file_prefix":"'"$FILE_PREFIX"'","audio_duration_sec":'"$AUDIO_DURATION_SEC"'}'

# ─────────────────────────────────────────────
# Background job: atualiza status no S3 a cada 30s
# ─────────────────────────────────────────────
update_progress_loop() {
  local log_file="/var/log/transcription.log"
  local start_ts
  start_ts=$(date +%s)

  while true; do
    sleep 30

    local now elapsed pct eta last_segment speed
    now=$(date +%s)
    elapsed=$(( now - start_ts ))

    # Conta segmentos processados (linhas com timestamps "[H:MM:SS" no log)
    local segments_done
    segments_done=$(grep -c '^\[' "$log_file" 2>/dev/null || echo 0)

    # Último segmento transcrito
    last_segment=$(grep '^\[' "$log_file" 2>/dev/null | tail -1 | head -c 120 || echo "")

    if [[ "$AUDIO_DURATION_SEC" -gt 0 && "$elapsed" -gt 0 ]]; then
      # Estima progresso via tempo real decorrido vs duração * fator de velocidade
      # Cada segmento do whisper tem ~30s de áudio; usa segmentos como proxy
      local total_segments=$(( AUDIO_DURATION_SEC / 30 + 1 ))
      if [[ "$total_segments" -gt 0 ]]; then
        pct=$(( segments_done * 100 / total_segments ))
        [[ "$pct" -gt 99 ]] && pct=99
      else
        pct=0
      fi

      if [[ "$segments_done" -gt 0 ]]; then
        local audio_processed=$(( segments_done * 30 ))
        speed=$(echo "scale=1; $audio_processed / $elapsed" | bc 2>/dev/null || echo "0")
        local remaining_audio=$(( AUDIO_DURATION_SEC - audio_processed ))
        [[ "$remaining_audio" -lt 0 ]] && remaining_audio=0
        if [[ "$elapsed" -gt 0 && "$segments_done" -gt 0 ]]; then
          local sec_per_segment=$(( elapsed / segments_done ))
          local remaining_segments=$(( total_segments - segments_done ))
          eta=$(( remaining_segments * sec_per_segment ))
          [[ "$eta" -lt 0 ]] && eta=0
        else
          eta=0
        fi
      else
        speed="0"
        eta=0
      fi
    else
      pct=0
      speed="0"
      eta=0
    fi

    # Escapa last_segment para JSON
    local escaped_segment
    escaped_segment=$(echo "$last_segment" | sed 's/"/\\"/g')

    local json
    json='{"phase":"transcribing","progress_pct":'"$pct"',"elapsed_sec":'"$elapsed"',"eta_sec":'"$eta"',"speed_factor":'"$speed"',"last_segment":"'"$escaped_segment"'","file_prefix":"'"$FILE_PREFIX"'"}'
    write_status "$json"
  done
}

update_progress_loop &
PROGRESS_PID=$!

# ─────────────────────────────────────────────
# Executar transcrição
# ─────────────────────────────────────────────
echo "=== [$(date)] Iniciando transcrição ==="
OUTPUT_FILENAME="${file_prefix}-transcricao.txt"
mkdir -p output

UV_PROJECT_ENVIRONMENT="$WORK_DIR/.venv" uv run transcribe.py \
  "input/$AUDIO_FILENAME" \
  --output "output/$OUTPUT_FILENAME" \
  --language ${language} \
  --model ${model} \
  --device cuda \
  --compute-type float16

# Para o background job de progresso
kill "$PROGRESS_PID" 2>/dev/null || true

# Upload da transcrição para o S3
echo "=== [$(date)] Fazendo upload da transcrição ==="
OUTPUT_KEY="output/$OUTPUT_FILENAME"
aws s3 cp "output/$OUTPUT_FILENAME" "s3://$BUCKET/$OUTPUT_KEY"

echo "=== [$(date)] Transcrição concluída: s3://$BUCKET/$OUTPUT_KEY ==="

# ─────────────────────────────────────────────
# Status: done
# ─────────────────────────────────────────────
write_status '{"phase":"done","progress_pct":100,"file_prefix":"'"$FILE_PREFIX"'","output_key":"'"$OUTPUT_KEY"'"}'

echo "=== [$(date)] Desligando instância ==="
shutdown -h now
