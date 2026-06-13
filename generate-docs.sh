#!/usr/bin/env bash
# generate-docs.sh — Gera ata e resumo .docx a partir de uma transcrição
# Uso: ./generate-docs.sh <transcricao.txt> --agenda <pauta.pdf> --description <desc>
set -euo pipefail

# ─────────────────────────────────────────────
# Defaults — edite os caminhos dos templates se necessário
# ─────────────────────────────────────────────
TEMPLATE_ATA="input/ata_reuniao.docx"
TEMPLATE_RESUMO="input/resumo_reuniao.docx"

# ─────────────────────────────────────────────
# Parse de argumentos
# ─────────────────────────────────────────────
TRANSCRIPT=""
AGENDA=""
DESCRIPTION=""
while [[ $# -gt 0 ]]; do
  case $1 in
    --agenda)       AGENDA="$2";       shift 2 ;;
    --description)  DESCRIPTION="$2"; shift 2 ;;
    --template-ata)    TEMPLATE_ATA="$2";    shift 2 ;;
    --template-resumo) TEMPLATE_RESUMO="$2"; shift 2 ;;
    -*)             echo "Opção desconhecida: $1"; exit 1 ;;
    *)              TRANSCRIPT="$1";   shift ;;
  esac
done

if [[ -z "$TRANSCRIPT" || -z "$AGENDA" || -z "$DESCRIPTION" ]]; then
  echo "Uso: $0 <transcricao.txt> --agenda <pauta.pdf> --description <desc>"
  echo ""
  echo "Opções:"
  echo "  --agenda PATH           PDF com a ordem do dia (obrigatório)"
  echo "  --description TEXT      Descrição para nomear os arquivos (obrigatório)"
  echo "  --template-ata PATH     Template .docx de ata (padrão: $TEMPLATE_ATA)"
  echo "  --template-resumo PATH  Template .docx de resumo (padrão: $TEMPLATE_RESUMO)"
  exit 1
fi

UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run generate-docs.py \
  --transcript "$TRANSCRIPT" \
  --agenda "$AGENDA" \
  --template-ata "$TEMPLATE_ATA" \
  --template-resumo "$TEMPLATE_RESUMO" \
  --description "$DESCRIPTION"
