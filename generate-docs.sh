#!/usr/bin/env bash
# generate-docs.sh — Gera ata e resumo .docx a partir de uma transcrição
#
# Uso: ./generate-docs.sh <transcricao.txt> --description <desc> [--agenda <pasta>]
#
# Estrutura de pastas esperada:
#   input/audio/    — arquivos de áudio
#   input/context/  — PDFs e .txt de pauta/contexto (pasta, pode estar vazia)
#   images/         — timbre.png e outros ativos estáticos
#   templates/      — ata_exemplo.txt e resumo_exemplo.txt
set -euo pipefail

TRANSCRIPT=""
AGENDA="input/context"
DESCRIPTION=""
while [[ $# -gt 0 ]]; do
  case $1 in
    --agenda)       AGENDA="$2";       shift 2 ;;
    --description)  DESCRIPTION="$2"; shift 2 ;;
    -*)             echo "Opção desconhecida: $1"; exit 1 ;;
    *)              TRANSCRIPT="$1";   shift ;;
  esac
done

if [[ -z "$TRANSCRIPT" || -z "$DESCRIPTION" ]]; then
  echo "Uso: $0 <transcricao.txt> --description <desc> [--agenda <pasta-contexto>]"
  echo ""
  echo "Opções:"
  echo "  --description TEXT   Descrição para nomear os arquivos (obrigatório)"
  echo "  --agenda PATH        Pasta com PDFs/.txt de contexto (padrão: input/context/)"
  exit 1
fi

UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run generate-docs.py \
  --transcript "$TRANSCRIPT" \
  --agenda "$AGENDA" \
  --description "$DESCRIPTION"
