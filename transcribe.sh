#!/usr/bin/env bash
# transcribe.sh — Orquestra o ciclo completo: transcrição na AWS + geração de documentos
# Uso: ./transcribe.sh --description <desc> [opções]
# O áudio é detectado automaticamente de input/audio/ (deve haver exatamente um arquivo).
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
_help() {
  cat <<EOF
Uso: $0 --description <desc> [opções]

O áudio é detectado automaticamente de input/audio/ (deve haver exatamente um arquivo).
Para especificar manualmente: $0 --audio <caminho> --description <desc>

Opções obrigatórias:
  --description TEXT       Prefixo para nomear todos os arquivos gerados
                           Ex: "assembleia-maio" → 20260514-assembleia-maio-ata.docx

Opções de entrada:
  --audio PATH             Força o uso de um arquivo de áudio específico
                           (padrão: detecta automaticamente em input/audio/)

Opções de transcrição:
  --language LANG          Idioma do áudio (padrão: pt)
  --model MODEL            Modelo Whisper: tiny, base, small, medium, large-v3 (padrão: large-v3)
  --force-upload           Reenvia o áudio ao S3 mesmo que já exista

Opções de infraestrutura:
  --no-spot                Usa instância on-demand em vez de spot (mais estável, mais caro)

Opções de documentos:
  --skip-docs              Pula a fase 2 (geração de ata e resumo) — entrega só a transcrição
                           Contexto: coloque PDFs/TXT em input/context/ para enriquecer a ata

  -h, --help               Exibe esta ajuda

Exemplos:
  # Fluxo completo (áudio detectado automaticamente)
  $0 --description "assembleia-maio"

  # Especificando o áudio manualmente
  $0 --audio input/audio/reuniao.m4a --description "assembleia-maio"

  # Só transcrição, sem gerar documentos
  $0 --description "assembleia-maio" --skip-docs

  # Com modelo menor (mais rápido, menor qualidade)
  $0 --description "assembleia-maio" --model medium

Saídas geradas em output/:
  YYYYMMDD-<description>-transcricao.txt
  YYYYMMDD-<description>-ata.docx
  YYYYMMDD-<description>-resumo.docx
EOF
  exit 0
}

AUDIO_FILE=""
DESCRIPTION=""
FORCE_UPLOAD="false"
SKIP_DOCS="false"
while [[ $# -gt 0 ]]; do
  case $1 in
    -h|--help)      _help ;;
    --description)  DESCRIPTION="$2"; shift 2 ;;
    --audio)        AUDIO_FILE="$2";  shift 2 ;;
    --language)     LANGUAGE="$2";    shift 2 ;;
    --model)        MODEL="$2";       shift 2 ;;
    --no-spot)      USE_SPOT="false"; shift ;;
    --force-upload) FORCE_UPLOAD="true"; shift ;;
    --skip-docs)    SKIP_DOCS="true"; shift ;;
    -*)            echo "Opção desconhecida: $1. Use --help para ver as opções."; exit 1 ;;
    *)             echo "Opção desconhecida: $1. Use --help para ver as opções."; exit 1 ;;
  esac
done

# Auto-detect audio file from input/audio/ if not specified
if [[ -z "$AUDIO_FILE" ]]; then
  AUDIO_DIR="input/audio"
  if [[ ! -d "$AUDIO_DIR" ]]; then
    echo "Erro: pasta $AUDIO_DIR não encontrada."
    exit 1
  fi
  mapfile -t AUDIO_FILES < <(find "$AUDIO_DIR" -maxdepth 1 -type f \( \
    -iname "*.mp3" -o -iname "*.mp4" -o -iname "*.m4a" -o -iname "*.wav" \
    -o -iname "*.ogg" -o -iname "*.flac" -o -iname "*.webm" -o -iname "*.mkv" \
  \) | sort)
  if [[ ${#AUDIO_FILES[@]} -eq 0 ]]; then
    echo "Erro: nenhum arquivo de áudio encontrado em $AUDIO_DIR"
    echo "Formatos suportados: mp3, mp4, m4a, wav, ogg, flac, webm, mkv"
    exit 1
  fi
  if [[ ${#AUDIO_FILES[@]} -gt 1 ]]; then
    echo "Erro: múltiplos arquivos de áudio encontrados em $AUDIO_DIR — especifique qual usar:"
    for f in "${AUDIO_FILES[@]}"; do echo "  $f"; done
    echo ""
    echo "Use: $0 --audio <arquivo> --description <desc>"
    exit 1
  fi
  AUDIO_FILE="${AUDIO_FILES[0]}"
  echo "  Áudio detectado automaticamente: $AUDIO_FILE"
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

DOCS_STATUS="sim"
[[ "$SKIP_DOCS" == "true" ]] && DOCS_STATUS="não (--skip-docs)"

echo "════════════════════════════════════════════"
echo "  Voice Transcription — AWS + Documentos"
echo "════════════════════════════════════════════"
echo "  Áudio       : $AUDIO_FILE"
echo "  Prefixo     : $FILE_PREFIX"
echo "  Bucket      : $BUCKET_NAME"
echo "  Idioma      : $LANGUAGE"
echo "  Modelo      : $MODEL"
echo "  Spot        : $USE_SPOT"
echo "  Gerar docs  : $DOCS_STATUS"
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
echo "  Baixando transcrição do S3..."
mkdir -p output

TRANSCRIPT_OK=false
if aws s3 cp "s3://$BUCKET_NAME/$S3_OUTPUT_KEY" "$LOCAL_OUTPUT" 2>/dev/null; then
  SIZE_KB=$(du -k "$LOCAL_OUTPUT" | cut -f1)
  echo "  ✓ Transcrição salva: $LOCAL_OUTPUT (${SIZE_KB} KB)"
  TRANSCRIPT_OK=true
else
  echo ""
  echo "  ✗ ERRO: transcrição não encontrada em s3://$BUCKET_NAME/$S3_OUTPUT_KEY"
  echo "    O arquivo pode não ter sido gerado por erro na EC2."
  echo "    Para investigar: aws ssm start-session --target $INSTANCE_ID --region us-east-1"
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

# ─────────────────────────────────────────────
# Fase 2: Geração de documentos
# ─────────────────────────────────────────────
echo ""
echo "════════════════════════════════════════════"
echo "  Fase 1 concluída — Transcrição AWS"
echo "════════════════════════════════════════════"

if [[ "$SKIP_DOCS" == "true" ]]; then
  echo ""
  echo "  ↷ Geração de documentos ignorada (--skip-docs)"
  echo ""
  echo "  Para gerar depois:"
  echo "  ./generate-docs.sh $LOCAL_OUTPUT --description \"$DESCRIPTION\""
  echo ""
  echo "════════════════════════════════════════════"
  echo "  Concluído!"
  [[ -f "$LOCAL_OUTPUT" ]] && echo "  Transcrição: $LOCAL_OUTPUT"
  echo "════════════════════════════════════════════"
  exit 0
fi

if [[ "$TRANSCRIPT_OK" == "false" ]]; then
  echo ""
  echo "  ✗ Fase 2 CANCELADA — arquivo de transcrição não encontrado"
  echo "    Caminho esperado: $LOCAL_OUTPUT"
  echo "    Corrija o erro acima e gere os documentos manualmente:"
  echo "    ./generate-docs.sh $LOCAL_OUTPUT --description \"$DESCRIPTION\""
  echo ""
  echo "════════════════════════════════════════════"
  exit 1
fi

echo ""
echo "▶ [Fase 2] Gerando ata e resumo..."
echo "  Transcrição : $LOCAL_OUTPUT"
echo "  Contexto    : input/context/ ($(ls input/context/ 2>/dev/null | wc -l | tr -d ' ') arquivo(s))"
echo "  Descrição   : $DESCRIPTION"
echo ""

UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run generate-docs.py \
  --transcript "$LOCAL_OUTPUT" \
  --description "$DESCRIPTION"

echo ""
echo "════════════════════════════════════════════"
echo "  Pipeline concluído com sucesso!"
echo "════════════════════════════════════════════"
ATA_FILE="output/$(date +%Y%m%d)-${NORM_DESC}-ata.docx"
RESUMO_FILE="output/$(date +%Y%m%d)-${NORM_DESC}-resumo.docx"
[[ -f "$LOCAL_OUTPUT" ]]  && echo "  Transcrição : $LOCAL_OUTPUT"
[[ -f "$ATA_FILE" ]]      && echo "  Ata         : $ATA_FILE"
[[ -f "$RESUMO_FILE" ]]   && echo "  Resumo      : $RESUMO_FILE"
echo "════════════════════════════════════════════"
