#!/usr/bin/env bash
# transcribe-aws.sh — Orquestra o ciclo completo de transcrição na AWS
# Uso: ./transcribe-aws.sh <arquivo-audio> --description <desc> [--language pt] [--model large-v3] [--force-upload]
set -euo pipefail

# ─────────────────────────────────────────────
# Configuração
# ─────────────────────────────────────────────
BUCKET_NAME="voice-transcription-adcond-2026"
TERRAFORM_TRANSIENT_DIR="terraform/transient"
LANGUAGE="pt"
MODEL="large-v3"
USE_SPOT="false"

# ─────────────────────────────────────────────
# Parse de argumentos
# ─────────────────────────────────────────────
AUDIO_FILE=""
DESCRIPTION=""
FORCE_UPLOAD="false"
while [[ $# -gt 0 ]]; do
  case $1 in
    --description)  DESCRIPTION="$2"; shift 2 ;;
    --language)     LANGUAGE="$2";    shift 2 ;;
    --model)        MODEL="$2";       shift 2 ;;
    --no-spot)      USE_SPOT="false"; shift ;;
    --force-upload) FORCE_UPLOAD="true"; shift ;;
    -*)            echo "Opção desconhecida: $1"; exit 1 ;;
    *)             AUDIO_FILE="$1";  shift ;;
  esac
done

if [[ -z "$AUDIO_FILE" ]]; then
  echo "Uso: $0 <arquivo-audio> --description <desc> [--language pt] [--model large-v3] [--no-spot]"
  exit 1
fi

if [[ -z "$DESCRIPTION" ]]; then
  echo "Erro: --description é obrigatório. Ex: --description \"assembleia-alexandria-maio\""
  exit 1
fi

if [[ ! -f "$AUDIO_FILE" ]]; then
  echo "Erro: arquivo não encontrado: $AUDIO_FILE"
  exit 1
fi

# ─────────────────────────────────────────────
# Prefixo de nomenclatura: YYYYMMDD-<description>
# ─────────────────────────────────────────────
DATE_PREFIX=$(date +%Y%m%d)
NORM_DESC=$(echo "$DESCRIPTION" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]/-/g' | sed 's/-\+/-/g' | sed 's/^-//;s/-$//')
FILE_PREFIX="${DATE_PREFIX}-${NORM_DESC}"

AUDIO_EXT="${AUDIO_FILE##*.}"
S3_INPUT_KEY="input/${FILE_PREFIX}.${AUDIO_EXT}"
S3_STATUS_KEY="status/${FILE_PREFIX}.json"
S3_OUTPUT_KEY="output/${FILE_PREFIX}-transcricao.txt"
LOCAL_OUTPUT="output/${FILE_PREFIX}-transcricao.txt"

echo "════════════════════════════════════════════"
echo "  Voice Transcription — AWS"
echo "════════════════════════════════════════════"
echo "  Áudio     : $AUDIO_FILE"
echo "  Prefixo   : $FILE_PREFIX"
echo "  Bucket    : $BUCKET_NAME"
echo "  Idioma    : $LANGUAGE"
echo "  Modelo    : $MODEL"
echo "  Spot      : $USE_SPOT"
echo "════════════════════════════════════════════"

# ─────────────────────────────────────────────
# Passo 1: Upload do código para o S3
# ─────────────────────────────────────────────
echo ""
echo "▶ [1/4] Enviando código para o S3..."
aws s3 cp transcribe.py   "s3://$BUCKET_NAME/code/transcribe.py"
aws s3 cp pyproject.toml  "s3://$BUCKET_NAME/code/pyproject.toml"
[[ -f uv.lock ]]      && aws s3 cp uv.lock      "s3://$BUCKET_NAME/code/uv.lock"
[[ -f upload_s3.py ]] && aws s3 cp upload_s3.py "s3://$BUCKET_NAME/code/upload_s3.py"
echo "  ✓ Código enviado"

# ─────────────────────────────────────────────
# Passo 2: Upload do áudio com multipart e progress bar
# ─────────────────────────────────────────────
echo ""
echo "▶ [2/4] Enviando áudio para o S3 (multipart)..."
AUDIO_EXISTS=false
if aws s3api head-object --bucket "$BUCKET_NAME" --key "$S3_INPUT_KEY" &>/dev/null; then
  AUDIO_EXISTS=true
fi

if [[ "$AUDIO_EXISTS" == "true" && "$FORCE_UPLOAD" == "false" ]]; then
  echo "  ↷ Áudio já existe no S3 — pulando upload (use --force-upload para forçar)"
  echo "    s3://$BUCKET_NAME/$S3_INPUT_KEY"
else
  UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run upload_s3.py \
    --file "$AUDIO_FILE" \
    --bucket "$BUCKET_NAME" \
    --key "$S3_INPUT_KEY"
  echo "  ✓ Áudio enviado: s3://$BUCKET_NAME/$S3_INPUT_KEY"
fi

# ─────────────────────────────────────────────
# Passo 3: Terraform apply (sobe a EC2)
# ─────────────────────────────────────────────
echo ""
echo "▶ [3/4] Criando infraestrutura (terraform apply)..."
cd "$TERRAFORM_TRANSIENT_DIR"

terraform init -upgrade -reconfigure -input=false

terraform apply \
  -var="bucket_name=$BUCKET_NAME" \
  -var="input_s3_key=$S3_INPUT_KEY" \
  -var="file_prefix=$FILE_PREFIX" \
  -var="language=$LANGUAGE" \
  -var="model=$MODEL" \
  -var="use_spot=$USE_SPOT" \
  -auto-approve

INSTANCE_ID=$(terraform output -raw instance_id)
echo "  ✓ Instância criada: $INSTANCE_ID"

cd - > /dev/null

# ─────────────────────────────────────────────
# Passo 4: Polling de progresso + aguardar conclusão
# ─────────────────────────────────────────────
echo ""
echo "▶ [4/4] Aguardando conclusão da transcrição..."
echo "  ℹ Progresso atualizado a cada 30s"
echo ""

STATUS_TMPFILE="/tmp/${FILE_PREFIX}-status.json"
DONE=false

while [[ "$DONE" == "false" ]]; do
  if aws s3 cp "s3://$BUCKET_NAME/$S3_STATUS_KEY" "$STATUS_TMPFILE" --quiet 2>/dev/null; then
    PHASE=$(python3 -c "import json; d=json.load(open('$STATUS_TMPFILE')); print(d.get('phase',''))" 2>/dev/null || echo "")
    PCT=$(python3 -c "import json; d=json.load(open('$STATUS_TMPFILE')); print(d.get('progress_pct','?'))" 2>/dev/null || echo "?")
    ETA=$(python3 -c "import json; d=json.load(open('$STATUS_TMPFILE')); print(d.get('eta_sec',''))" 2>/dev/null || echo "")
    SPEED=$(python3 -c "import json; d=json.load(open('$STATUS_TMPFILE')); print(d.get('speed_factor',''))" 2>/dev/null || echo "")
    LAST=$(python3 -c "import json; d=json.load(open('$STATUS_TMPFILE')); print(d.get('last_segment',''))" 2>/dev/null || echo "")

    if [[ "$PHASE" == "done" ]]; then
      echo "  ✓ Transcrição concluída na EC2!"
      DONE=true
      break
    fi

    ETA_STR=""
    if [[ -n "$ETA" && "$ETA" =~ ^[0-9]+$ && "$ETA" -gt 0 ]]; then
      ETA_STR=" · ETA $(date -u -d "@$ETA" +%H:%M:%S 2>/dev/null || echo "${ETA}s")"
    fi

    SPEED_STR=""
    if [[ -n "$SPEED" && "$SPEED" != "0" && "$SPEED" != "0.0" ]]; then
      SPEED_STR=" · ${SPEED}x real-time"
    fi

    printf "  [%s] %s%%%s%s\n" "$(date +%H:%M:%S)" "$PCT" "$ETA_STR" "$SPEED_STR"
    [[ -n "$LAST" ]] && printf "  └─ %s\n" "$LAST"
  else
    EC2_STATE=$(aws ec2 describe-instances \
      --instance-ids "$INSTANCE_ID" \
      --query "Reservations[0].Instances[0].State.Name" \
      --output text 2>/dev/null || echo "unknown")

    if [[ "$EC2_STATE" == "terminated" || "$EC2_STATE" == "stopped" ]]; then
      echo "  ✓ Instância $EC2_STATE — verificando resultado..."
      DONE=true
      break
    fi

    echo "  Aguardando EC2 inicializar... ($(date +%H:%M:%S))"
  fi

  sleep 30
done

rm -f "$STATUS_TMPFILE"

# ─────────────────────────────────────────────
# Download da transcrição
# ─────────────────────────────────────────────
echo ""
echo "  Baixando transcrição..."
mkdir -p output

if aws s3 cp "s3://$BUCKET_NAME/$S3_OUTPUT_KEY" "$LOCAL_OUTPUT" 2>/dev/null; then
  echo "  ✓ Transcrição salva em: $LOCAL_OUTPUT"
else
  echo "  ⚠ Transcrição não encontrada em s3://$BUCKET_NAME/$S3_OUTPUT_KEY"
  echo "    Verifique o log: aws ssm start-session --target $INSTANCE_ID --region us-east-1"
fi

# Remove status do S3
aws s3 rm "s3://$BUCKET_NAME/$S3_STATUS_KEY" --quiet 2>/dev/null || true

# ─────────────────────────────────────────────
# Limpeza: terraform destroy
# ─────────────────────────────────────────────
echo ""
echo "▶ Destruindo infraestrutura efêmera (terraform destroy)..."
cd "$TERRAFORM_TRANSIENT_DIR"
terraform destroy \
  -var="bucket_name=$BUCKET_NAME" \
  -var="input_s3_key=$S3_INPUT_KEY" \
  -var="file_prefix=$FILE_PREFIX" \
  -var="language=$LANGUAGE" \
  -var="model=$MODEL" \
  -var="use_spot=$USE_SPOT" \
  -auto-approve
cd - > /dev/null

echo "  ✓ Infraestrutura destruída"
echo ""
echo "════════════════════════════════════════════"
echo "  Concluído!"
[[ -f "$LOCAL_OUTPUT" ]] && echo "  Resultado : $LOCAL_OUTPUT"
echo ""
echo "  Próximo passo — gerar documentos:"
echo "  UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run generate-docs.py \\"
echo "    --transcript $LOCAL_OUTPUT \\"
echo "    --agenda input/<pauta>.pdf \\"
echo "    --template-ata input/ata_reuniao.docx \\"
echo "    --template-resumo input/resumo_reuniao.docx \\"
echo "    --description \"$DESCRIPTION\""
echo "════════════════════════════════════════════"
