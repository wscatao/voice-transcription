#!/usr/bin/env bash
# transcribe-aws.sh — Orquestra o ciclo completo de transcrição na AWS
# Uso: ./transcribe-aws.sh <arquivo-audio> [--language pt] [--model large-v3]
set -euo pipefail

# ─────────────────────────────────────────────
# Configuração (edite antes de usar)
# ─────────────────────────────────────────────
BUCKET_NAME="voice-transcription-adcond-2026"  # altere aqui
TERRAFORM_TRANSIENT_DIR="terraform/transient"
TERRAFORM_PERMANENT_DIR="terraform/permanent"
LANGUAGE="pt"
MODEL="large-v3"
USE_SPOT="true"

# ─────────────────────────────────────────────
# Parse de argumentos
# ─────────────────────────────────────────────
AUDIO_FILE=""
while [[ $# -gt 0 ]]; do
  case $1 in
    --language) LANGUAGE="$2"; shift 2 ;;
    --model)    MODEL="$2";    shift 2 ;;
    --no-spot)  USE_SPOT="false"; shift ;;
    -*)         echo "Opção desconhecida: $1"; exit 1 ;;
    *)          AUDIO_FILE="$1"; shift ;;
  esac
done

if [[ -z "$AUDIO_FILE" ]]; then
  echo "Uso: $0 <arquivo-audio> [--language pt] [--model large-v3] [--no-spot]"
  exit 1
fi

if [[ ! -f "$AUDIO_FILE" ]]; then
  echo "Erro: arquivo não encontrado: $AUDIO_FILE"
  exit 1
fi

AUDIO_FILENAME=$(basename "$AUDIO_FILE")
S3_INPUT_KEY="input/$AUDIO_FILENAME"

echo "════════════════════════════════════════════"
echo "  Voice Transcription — AWS"
echo "════════════════════════════════════════════"
echo "  Áudio   : $AUDIO_FILE"
echo "  Bucket  : $BUCKET_NAME"
echo "  Idioma  : $LANGUAGE"
echo "  Modelo  : $MODEL"
echo "  Spot    : $USE_SPOT"
echo "════════════════════════════════════════════"

# ─────────────────────────────────────────────
# Passo 1: Upload do código para o S3
# ─────────────────────────────────────────────
echo ""
echo "▶ [1/4] Enviando código para o S3..."
aws s3 cp transcribe.py   "s3://$BUCKET_NAME/code/transcribe.py"
aws s3 cp pyproject.toml  "s3://$BUCKET_NAME/code/pyproject.toml"
[[ -f uv.lock ]] && aws s3 cp uv.lock "s3://$BUCKET_NAME/code/uv.lock"
echo "  ✓ Código enviado"

# ─────────────────────────────────────────────
# Passo 2: Upload do áudio para o S3
# ─────────────────────────────────────────────
echo ""
echo "▶ [2/4] Enviando áudio para o S3..."
aws s3 cp "$AUDIO_FILE" "s3://$BUCKET_NAME/$S3_INPUT_KEY"
echo "  ✓ Áudio enviado: s3://$BUCKET_NAME/$S3_INPUT_KEY"

# ─────────────────────────────────────────────
# Passo 3: Terraform apply (sobe a EC2)
# ─────────────────────────────────────────────
echo ""
echo "▶ [3/4] Criando infraestrutura (terraform apply)..."
cd "$TERRAFORM_TRANSIENT_DIR"

terraform init -upgrade -reconfigure

terraform apply \
  -var="bucket_name=$BUCKET_NAME" \
  -var="input_s3_key=$S3_INPUT_KEY" \
  -var="language=$LANGUAGE" \
  -var="model=$MODEL" \
  -var="use_spot=$USE_SPOT" \
  -auto-approve

INSTANCE_ID=$(terraform output -raw instance_id)
echo "  ✓ Instância criada: $INSTANCE_ID"
echo "  ℹ A EC2 está rodando o script de transcrição via User Data"
echo "  ℹ A instância vai se auto-destruir ao terminar"

# ─────────────────────────────────────────────
# Passo 4: Aguardar conclusão e baixar resultado
# ─────────────────────────────────────────────
echo ""
echo "▶ [4/4] Aguardando conclusão da transcrição..."
echo "  ℹ Isso pode levar vários minutos dependendo do tamanho do áudio"
echo "  ℹ Acompanhe o log: aws ssm start-session --target $INSTANCE_ID"
echo ""

# Aguarda a instância terminar (sinal de que o script concluiu)
echo "  Monitorando estado da instância..."
while true; do
  STATE=$(aws ec2 describe-instances \
    --instance-ids "$INSTANCE_ID" \
    --query "Reservations[0].Instances[0].State.Name" \
    --output text 2>/dev/null || echo "unknown")

  echo "  Estado: $STATE — $(date '+%H:%M:%S')"

  if [[ "$STATE" == "terminated" ]]; then
    echo "  ✓ Instância terminada — transcrição concluída!"
    break
  elif [[ "$STATE" == "stopped" ]]; then
    echo "  ✓ Instância parada — transcrição concluída!"
    break
  fi

  sleep 30
done

# Baixar transcrição do S3
echo ""
echo "  Baixando transcrição..."
mkdir -p output
TRANSCRIPT_KEY=$(aws s3 ls "s3://$BUCKET_NAME/output/" \
  --recursive \
  --query "sort_by(Contents, &LastModified)[-1].Key" \
  --output text 2>/dev/null || echo "")

if [[ -n "$TRANSCRIPT_KEY" && "$TRANSCRIPT_KEY" != "None" ]]; then
  OUTPUT_FILE="output/$(basename "$TRANSCRIPT_KEY")"
  aws s3 cp "s3://$BUCKET_NAME/$TRANSCRIPT_KEY" "$OUTPUT_FILE"
  echo "  ✓ Transcrição salva em: $OUTPUT_FILE"
else
  echo "  ⚠ Transcrição não encontrada no S3. Verifique o log da instância."
fi

# ─────────────────────────────────────────────
# Limpeza: terraform destroy
# ─────────────────────────────────────────────
echo ""
echo "▶ Destruindo infraestrutura efêmera (terraform destroy)..."
terraform destroy \
  -var="bucket_name=$BUCKET_NAME" \
  -var="input_s3_key=$S3_INPUT_KEY" \
  -var="language=$LANGUAGE" \
  -var="model=$MODEL" \
  -var="use_spot=$USE_SPOT" \
  -auto-approve

echo "  ✓ Infraestrutura destruída"
echo ""
echo "════════════════════════════════════════════"
echo "  Concluído!"
[[ -n "${OUTPUT_FILE:-}" ]] && echo "  Resultado: $OUTPUT_FILE"
echo "════════════════════════════════════════════"
