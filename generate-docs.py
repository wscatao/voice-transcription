#!/usr/bin/env python3
"""Generate formatted .docx documents (ata + resumo) from a meeting transcript using OpenRouter."""

import argparse
import copy
import itertools
import os
import sys
import threading
import time
from datetime import date
from pathlib import Path

import httpx
import structlog
from docx import Document
from docx.oxml.ns import qn
from dotenv import load_dotenv
from pypdf import PdfReader

from upload_s3 import make_filename, normalize_description

load_dotenv()
log = structlog.get_logger()

OPENROUTER_API_URL = "https://openrouter.ai/api/v1/chat/completions"
MODEL = "google/gemini-2.0-flash-lite-001"


# ─────────────────────────────────────────────
# API key
# ─────────────────────────────────────────────

def get_api_key() -> str:
    key = os.environ.get("OPENROUTER_API_KEY", "")
    if not key:
        print(
            "Erro: OPENROUTER_API_KEY não encontrada.\n"
            "Defina a variável de ambiente ou crie um arquivo .env com:\n"
            "  OPENROUTER_API_KEY=sk-or-...",
            file=sys.stderr,
        )
        sys.exit(1)
    return key


# ─────────────────────────────────────────────
# Extração de texto
# ─────────────────────────────────────────────

def extract_pdf_text(pdf_path: Path) -> str:
    reader = PdfReader(str(pdf_path))
    pages = [page.extract_text() or "" for page in reader.pages]
    return "\n".join(pages).strip()


def extract_docx_text(docx_path: Path) -> str:
    doc = Document(str(docx_path))
    paragraphs = [p.text for p in doc.paragraphs if p.text.strip()]
    for table in doc.tables:
        for row in table.rows:
            for cell in row.cells:
                if cell.text.strip():
                    paragraphs.append(cell.text.strip())
    return "\n".join(paragraphs)


# ─────────────────────────────────────────────
# OpenRouter API
# ─────────────────────────────────────────────

def call_openrouter(system: str, user_message: str, api_key: str) -> str:
    headers = {
        "Authorization": f"Bearer {api_key}",
        "Content-Type": "application/json",
    }
    payload = {
        "model": MODEL,
        "messages": [
            {"role": "system", "content": system},
            {"role": "user", "content": user_message},
        ],
    }
    try:
        response = httpx.post(OPENROUTER_API_URL, headers=headers, json=payload, timeout=300)
        response.raise_for_status()
    except httpx.HTTPStatusError as e:
        print(
            f"Erro HTTP {e.response.status_code} ao chamar OpenRouter:\n{e.response.text}",
            file=sys.stderr,
        )
        sys.exit(1)
    except httpx.RequestError as e:
        print(f"Erro de conexão ao chamar OpenRouter: {e}", file=sys.stderr)
        sys.exit(1)

    data = response.json()
    return data["choices"][0]["message"]["content"]


# ─────────────────────────────────────────────
# Geração do .docx
# ─────────────────────────────────────────────

def _clear_body(doc: Document) -> None:
    """Remove all paragraphs and tables from the document body, keeping styles and header."""
    body = doc.element.body
    # Remove all child elements except sectPr (section properties / header links)
    to_remove = [
        child for child in body
        if child.tag != qn("w:sectPr")
    ]
    for child in to_remove:
        body.remove(child)


def _add_paragraph(doc: Document, text: str, style: str) -> None:
    try:
        doc.add_paragraph(text, style=style)
    except Exception:
        doc.add_paragraph(text)


def clone_template_with_content(template_path: Path, markdown_content: str, output_path: Path) -> None:
    """Clone a .docx template (preserving header/styles) and fill body with markdown content."""
    doc = Document(str(template_path))
    _clear_body(doc)

    try:
        _fill_from_markdown(doc, markdown_content)
    except Exception as e:
        log.warning("markdown_parse_failed", error=str(e), fallback="plain_text")
        doc.add_paragraph(markdown_content)

    output_path.parent.mkdir(parents=True, exist_ok=True)
    doc.save(str(output_path))


def _fill_from_markdown(doc: Document, markdown: str) -> None:
    """Map markdown headings and paragraphs to Word styles."""
    for line in markdown.splitlines():
        stripped = line.rstrip()

        if stripped.startswith("### "):
            _add_paragraph(doc, stripped[4:], "Heading 3")
        elif stripped.startswith("## "):
            _add_paragraph(doc, stripped[3:], "Heading 2")
        elif stripped.startswith("# "):
            _add_paragraph(doc, stripped[2:], "Heading 1")
        elif stripped.startswith("- ") or stripped.startswith("* "):
            _add_paragraph(doc, stripped[2:], "List Bullet")
        elif stripped == "":
            continue
        else:
            _add_paragraph(doc, stripped, "Normal")


# ─────────────────────────────────────────────
# Prompts
# ─────────────────────────────────────────────

def build_ata_prompt(agenda_text: str, template_text: str, transcript: str) -> tuple[str, str]:
    system = (
        "Você é um secretário profissional especializado em redigir atas de assembleias de condomínio. "
        "Escreve em português formal brasileiro. "
        "Produz documentos estruturados, objetivos e juridicamente corretos. "
        "Nunca inventa informações — baseia-se exclusivamente no conteúdo fornecido."
    )
    user = f"""A seguir você recebe três informações para redigir uma ata de reunião.

## ORDEM DO DIA (pauta da reunião)
{agenda_text}

## EXEMPLO DE ATA (use como referência de formato e estilo)
{template_text}

## TRANSCRIÇÃO DA REUNIÃO
{transcript}

## INSTRUÇÃO
Redija a ata completa desta reunião no mesmo estilo e estrutura do exemplo acima.
Use Markdown com headers ## para seções principais e ### para subseções.
Inclua: abertura, verificação de presença (se mencionada), discussão de cada item da ordem do dia com as deliberações tomadas, encaminhamentos e encerramento.
Não invente informações. Se algo não foi mencionado na transcrição, omita a seção correspondente."""
    return system, user


def build_resumo_prompt(agenda_text: str, template_text: str, transcript: str) -> tuple[str, str]:
    system = (
        "Você é um analista executivo especializado em sintetizar reuniões de condomínio. "
        "Escreve em português formal brasileiro. "
        "Produz resumos claros, objetivos e acionáveis, focando em decisões e encaminhamentos. "
        "Nunca inventa informações — baseia-se exclusivamente no conteúdo fornecido."
    )
    user = f"""A seguir você recebe três informações para redigir um resumo executivo de reunião.

## ORDEM DO DIA (pauta da reunião)
{agenda_text}

## EXEMPLO DE RESUMO (use como referência de formato e estilo)
{template_text}

## TRANSCRIÇÃO DA REUNIÃO
{transcript}

## INSTRUÇÃO
Redija o resumo executivo desta reunião no mesmo estilo e estrutura do exemplo acima.
Use Markdown com headers ## para cada item da pauta.
Para cada item inclua: o que foi discutido, a decisão tomada (aprovado/reprovado/adiado) e os encaminhamentos.
Ao final, inclua uma seção ## Próximos Passos com todos os encaminhamentos consolidados.
Seja conciso — o resumo deve caber em 1-2 páginas."""
    return system, user


# ─────────────────────────────────────────────
# CLI
# ─────────────────────────────────────────────

def _parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Gera ata e resumo .docx a partir de transcrição de reunião via OpenRouter.",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=(
            "Exemplo:\n"
            "  UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run generate-docs.py \\\n"
            "    --transcript output/20260514-assembleia-alexandria-transcricao.txt \\\n"
            "    --agenda input/ordem_dia_reuniao.pdf \\\n"
            "    --template-ata input/ata_reuniao.docx \\\n"
            "    --template-resumo input/resumo_reuniao.docx \\\n"
            "    --description \"assembleia-alexandria-maio\""
        ),
    )
    parser.add_argument("--transcript", required=True, type=Path, help="Arquivo .txt com a transcrição")
    parser.add_argument("--agenda", required=True, type=Path, help="Arquivo PDF com a ordem do dia")
    parser.add_argument("--template-ata", required=True, type=Path, help="Template .docx de ata")
    parser.add_argument("--template-resumo", required=True, type=Path, help="Template .docx de resumo")
    parser.add_argument("--description", required=True, help="Descrição para nomear os arquivos de saída")
    return parser.parse_args()


def _fmt_elapsed(seconds: float) -> str:
    if seconds < 60:
        return f"{seconds:.0f}s"
    return f"{int(seconds // 60)}m{int(seconds % 60):02d}s"


def _spinner(label: str, stop_event: threading.Event) -> None:
    frames = itertools.cycle(["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"])
    start = time.time()
    while not stop_event.is_set():
        elapsed = _fmt_elapsed(time.time() - start)
        print(f"\r  {next(frames)} {label} ({elapsed})", end="", flush=True)
        time.sleep(0.1)
    print("\r", end="", flush=True)  # limpa a linha do spinner


def _with_spinner(label: str, fn):
    stop = threading.Event()
    t = threading.Thread(target=_spinner, args=(label, stop), daemon=True)
    t.start()
    start = time.time()
    try:
        result = fn()
    finally:
        stop.set()
        t.join()
    return result, time.time() - start


def main() -> None:
    args = _parse_args()

    # Valida inputs
    for path, label in [
        (args.transcript, "transcrição"),
        (args.agenda, "agenda PDF"),
        (args.template_ata, "template ata"),
        (args.template_resumo, "template resumo"),
    ]:
        if not path.exists():
            print(f"Erro: arquivo de {label} não encontrado: {path}", file=sys.stderr)
            sys.exit(1)

    api_key = get_api_key()

    # Nomes de saída
    today = date.today()
    ata_filename = make_filename(args.description, today, "ata", "docx")
    resumo_filename = make_filename(args.description, today, "resumo", "docx")
    output_dir = Path("output")
    ata_path = output_dir / ata_filename
    resumo_path = output_dir / resumo_filename

    total_start = time.time()

    print("════════════════════════════════════════════")
    print("  Geração de Documentos")
    print("════════════════════════════════════════════")
    print(f"  Transcrição : {args.transcript}")
    print(f"  Agenda      : {args.agenda}")
    print(f"  Modelo      : {MODEL}")
    print(f"  Ata saída   : {ata_path}")
    print(f"  Resumo saída: {resumo_path}")
    print("════════════════════════════════════════════")

    # ── Lê transcrição ──────────────────────────
    print("\n▶ [1/5] Lendo transcrição...")
    t0 = time.time()
    transcript = args.transcript.read_text(encoding="utf-8")
    size_kb = args.transcript.stat().st_size / 1024
    print(f"  ✓ {size_kb:.0f} KB · {len(transcript.split()):,} palavras ({_fmt_elapsed(time.time() - t0)})")

    # ── Extrai agenda PDF ────────────────────────
    print("▶ [2/5] Extraindo texto da agenda PDF...")
    t0 = time.time()
    agenda_text = extract_pdf_text(args.agenda)
    print(f"  ✓ {len(agenda_text)} caracteres extraídos ({_fmt_elapsed(time.time() - t0)})")

    # ── Lê templates ────────────────────────────
    print("▶ [3/5] Lendo templates de referência...")
    t0 = time.time()
    template_ata_text = extract_docx_text(args.template_ata)
    template_resumo_text = extract_docx_text(args.template_resumo)
    print(f"  ✓ Ata: {len(template_ata_text)} chars · Resumo: {len(template_resumo_text)} chars ({_fmt_elapsed(time.time() - t0)})")

    # ── Gera ata ────────────────────────────────
    print("▶ [4/5] Gerando ata via OpenRouter...")
    system_ata, user_ata = build_ata_prompt(agenda_text, template_ata_text, transcript)
    ata_content, elapsed = _with_spinner("Aguardando resposta da API", lambda: call_openrouter(system_ata, user_ata, api_key))
    print(f"  ✓ Ata gerada · {len(ata_content.split()):,} palavras ({_fmt_elapsed(elapsed)})")

    print("  Salvando ata.docx...")
    clone_template_with_content(args.template_ata, ata_content, ata_path)
    print(f"  ✓ {ata_path}")

    # ── Gera resumo ─────────────────────────────
    print("▶ [5/5] Gerando resumo via OpenRouter...")
    system_resumo, user_resumo = build_resumo_prompt(agenda_text, template_resumo_text, transcript)
    resumo_content, elapsed = _with_spinner("Aguardando resposta da API", lambda: call_openrouter(system_resumo, user_resumo, api_key))
    print(f"  ✓ Resumo gerado · {len(resumo_content.split()):,} palavras ({_fmt_elapsed(elapsed)})")

    print("  Salvando resumo.docx...")
    clone_template_with_content(args.template_resumo, resumo_content, resumo_path)
    print(f"  ✓ {resumo_path}")

    total = _fmt_elapsed(time.time() - total_start)
    print("\n════════════════════════════════════════════")
    print(f"  Concluído em {total}")
    print(f"  Ata    : {ata_path.resolve()}")
    print(f"  Resumo : {resumo_path.resolve()}")
    print("════════════════════════════════════════════")


if __name__ == "__main__":
    main()
