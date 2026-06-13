#!/usr/bin/env python3
"""Generate formatted .docx documents (ata + resumo) from a meeting transcript using OpenRouter."""

import argparse
import itertools
import os
import re
import subprocess
import sys
import tempfile
import threading
import time
from datetime import date
from pathlib import Path

import boto3
import httpx
import structlog
from botocore.exceptions import ClientError, NoCredentialsError
from docx import Document
from docx.enum.style import WD_STYLE_TYPE
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.oxml.ns import qn
from docx.shared import Cm, Pt, RGBColor
from dotenv import load_dotenv
from pypdf import PdfReader

from upload_s3 import make_filename

load_dotenv()
log = structlog.get_logger()

OPENROUTER_API_URL = "https://openrouter.ai/api/v1/chat/completions"
MODEL = "anthropic/claude-sonnet-4-6"

# Width of letterhead image inside the Word header (same as original template)
LETTERHEAD_WIDTH_CM = 6.24

# S3 templates — canonical local paths and their S3 keys
S3_BUCKET = "voice-transcription-adcond-2026"
TEMPLATE_FILES: list[tuple[Path, str]] = [
    (Path("input/ata_reuniao.docx"),    "templates/ata_reuniao.docx"),
    (Path("input/resumo_reuniao.docx"), "templates/resumo_reuniao.docx"),
    (Path("input/timbre.png"),          "templates/timbre.png"),
]


# ─────────────────────────────────────────────
# Templates S3 sync
# ─────────────────────────────────────────────

def ensure_templates() -> None:
    """Download any missing template files from S3 before processing begins.

    Checks only the canonical paths (input/*.docx, input/timbre.png).
    No-op if all files are already present locally.
    """
    missing = [(local, key) for local, key in TEMPLATE_FILES if not local.exists()]
    if not missing:
        return

    print("▶ Templates ausentes — baixando do S3...")
    try:
        s3 = boto3.client("s3")
        for local_path, s3_key in missing:
            local_path.parent.mkdir(parents=True, exist_ok=True)
            log.info("baixando template do S3", key=s3_key, dest=str(local_path))
            print(f"  Baixando s3://{S3_BUCKET}/{s3_key} → {local_path}...")
            try:
                s3.download_file(S3_BUCKET, s3_key, str(local_path))
                size_kb = local_path.stat().st_size / 1024
                print(f"  ✓ {local_path.name} ({size_kb:.0f} KB)")
            except ClientError as e:
                code = e.response["Error"]["Code"]
                if code in ("404", "NoSuchKey"):
                    print(
                        f"Erro: template não encontrado no S3: s3://{S3_BUCKET}/{s3_key}\n"
                        "Execute 'uv run manage-templates.py upload' para publicar os templates.",
                        file=sys.stderr,
                    )
                else:
                    print(f"Erro S3 ao baixar {s3_key}: {e}", file=sys.stderr)
                sys.exit(1)
    except NoCredentialsError:
        print(
            "Erro: credenciais AWS não encontradas. Configure com: aws configure",
            file=sys.stderr,
        )
        sys.exit(1)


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
# Geração do .docx  (pandoc + python-docx para estilos)
# ─────────────────────────────────────────────

def _replace_header_image(doc: Document, letterhead_path: Path) -> bool:
    """Replace the picture in the default header using python-docx's picture API.

    Clears all runs from the paragraph that contains a drawing, then re-inserts
    the new image using add_picture() so that Word receives properly formed Drawing ML
    with correct dimensions and image relationship.
    """
    header = doc.sections[0].header
    for para in header.paragraphs:
        # Look for any <w:drawing> descendant in this paragraph's XML
        if not para._p.findall(f".//{qn('w:drawing')}"):
            continue
        # Remove every run (the drawing lives inside a <w:r>)
        for run in list(para.runs):
            para._p.remove(run._r)
        # Insert new picture via python-docx API — handles DPI, extent, and rels correctly
        run = para.add_run()
        run.add_picture(str(letterhead_path), width=Cm(LETTERHEAD_WIDTH_CM))
        log.info("letterhead substituído via add_picture", path=str(letterhead_path))
        return True
    return False


def _prepare_reference_doc(
    template_path: Path,
    output_path: Path,
    letterhead_path: Path | None = None,
) -> None:
    """Configure Word named styles in the template and optionally replace the header image.

    pandoc maps Markdown elements to named Word styles.  This function sets those styles
    to Arial black so headings don't render in the Word default blue.  It also adds
    pandoc-specific body-text styles (First Paragraph, Body Text, Compact) if they are
    absent from the template, so pandoc inherits our formatting rather than its own defaults.
    """
    doc = Document(str(template_path))

    BLACK = RGBColor(0, 0, 0)
    style_config = [
        # name,               pt,  bold,  align,                        before, after
        ("Heading 1",         13,  True,  WD_ALIGN_PARAGRAPH.CENTER,    16,     3),
        ("Heading 2",         11,  True,  WD_ALIGN_PARAGRAPH.LEFT,      14,     7),
        ("Heading 3",         11,  True,  WD_ALIGN_PARAGRAPH.LEFT,      12,     7),
        # pandoc body-text styles — add them if absent so our formatting wins
        ("Normal",            11,  False, WD_ALIGN_PARAGRAPH.JUSTIFY,    5,     5),
        ("First Paragraph",   11,  False, WD_ALIGN_PARAGRAPH.JUSTIFY,    5,     5),
        ("Body Text",         11,  False, WD_ALIGN_PARAGRAPH.JUSTIFY,    5,     5),
        ("Compact",           11,  False, WD_ALIGN_PARAGRAPH.JUSTIFY,    2,     2),
        ("List Paragraph",    11,  False, WD_ALIGN_PARAGRAPH.JUSTIFY,    4,     4),
        # Signature style — used for the vertical signature blocks
        ("Signature",         11,  False, WD_ALIGN_PARAGRAPH.CENTER,    16,     4),
    ]

    for name, size_pt, bold, align, before_pt, after_pt in style_config:
        s = next((st for st in doc.styles if st.name == name), None)
        if s is None:
            s = doc.styles.add_style(name, WD_STYLE_TYPE.PARAGRAPH)
        s.font.name = "Arial"
        s.font.size = Pt(size_pt)
        s.font.bold = bold
        s.font.color.rgb = BLACK
        s.paragraph_format.alignment = align
        s.paragraph_format.space_before = Pt(before_pt)
        s.paragraph_format.space_after = Pt(after_pt)

    if letterhead_path is not None and letterhead_path.exists():
        if not _replace_header_image(doc, letterhead_path):
            log.warning(
                "nenhuma imagem encontrada no cabeçalho do template",
                letterhead=str(letterhead_path),
            )

    doc.save(str(output_path))


_SIGNATURE_RE = re.compile(
    r"^---\s*assinatura:\s*(.+?)\s*,\s*(.+?)\s*---$",
    re.IGNORECASE,
)


def _preprocess_markdown(content: str) -> str:
    """Convert ``--- assinatura: Nome, Cargo ---`` markers to pandoc custom-style div blocks.

    Each signature becomes a centered block using the 'Signature' Word style:

        ::: {custom-style="Signature"}
        _________________________

        **Nome**

        Cargo
        :::
    """
    lines = content.splitlines()
    out: list[str] = []
    for line in lines:
        m = _SIGNATURE_RE.match(line.strip())
        if m:
            nome, cargo = m.group(1).strip(), m.group(2).strip()
            out.append("")
            out.append('::: {custom-style="Signature"}')
            out.append("")
            out.append(r"\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_\_")
            out.append("")
            out.append(f"**{nome}**")
            out.append("")
            out.append(cargo)
            out.append("")
            out.append(":::")
            out.append("")
        else:
            out.append(line)
    return "\n".join(out)


def clone_template_with_content(
    template_path: Path,
    markdown_content: str,
    output_path: Path,
    letterhead_path: Path | None = None,
) -> None:
    """Generate .docx from Markdown using pandoc with a style-configured reference document."""
    output_path.parent.mkdir(parents=True, exist_ok=True)

    processed = _preprocess_markdown(markdown_content)

    with tempfile.TemporaryDirectory() as tmpdir:
        tmp = Path(tmpdir)

        ref_path = tmp / "reference.docx"
        _prepare_reference_doc(template_path, ref_path, letterhead_path)

        md_path = tmp / "content.md"
        md_path.write_text(processed, encoding="utf-8")

        try:
            result = subprocess.run(
                [
                    "pandoc",
                    str(md_path),
                    "--reference-doc", str(ref_path),
                    "--output", str(output_path),
                ],
                check=True,
                capture_output=True,
                text=True,
            )
            if result.stderr:
                log.warning("pandoc aviso", stderr=result.stderr)
        except FileNotFoundError:
            print(
                "Erro: pandoc não encontrado. Instale com: sudo apt install pandoc",
                file=sys.stderr,
            )
            sys.exit(1)
        except subprocess.CalledProcessError as e:
            log.error("pandoc falhou", stderr=e.stderr, returncode=e.returncode)
            raise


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
    agenda_section = f"\n## ORDEM DO DIA (pauta da reunião)\n{agenda_text}\n" if agenda_text else ""
    user = f"""A seguir você recebe informações para redigir uma ata de reunião.
{agenda_section}
## EXEMPLO DE ATA (use como referência de formato e estilo)
{template_text}

## TRANSCRIÇÃO DA REUNIÃO
{transcript}

## INSTRUÇÃO
Redija a ata completa desta reunião no mesmo estilo e estrutura do exemplo acima.
Inclua: abertura, verificação de presença (se mencionada), discussão de cada item da ordem do dia com as deliberações tomadas, encaminhamentos e encerramento.
Não invente informações. Se algo não foi mencionado na transcrição, omita a seção correspondente.

Ao final da ata, após o encerramento, inclua as assinaturas dos signatários identificados na reunião (síndico, subsíndico, conselheiros).
Para cada signatário use EXATAMENTE este formato, uma linha por pessoa:

--- assinatura: Nome Completo, Cargo ---

Exemplo:
--- assinatura: Fátima Aparecida Silva, Presidente da Mesa ---
--- assinatura: Amaury Costa, Secretário ---

Use APENAS os seguintes elementos Markdown para o corpo do texto:
- `# Título`, `## Seção`, `### Subseção` para hierarquia de seções
- `**texto**` para negrito (nomes de votantes, decisões aprovadas, valores)
- `- item` para listas com marcadores
- `1. item` para listas numeradas
Não use tabelas, HTML, blocos de código, itálico ou qualquer outro elemento além dos listados acima e das linhas de assinatura."""
    return system, user


def build_resumo_prompt(agenda_text: str, template_text: str, transcript: str) -> tuple[str, str]:
    system = (
        "Você é um analista executivo especializado em sintetizar reuniões de condomínio. "
        "Escreve em português formal brasileiro. "
        "Produz resumos claros, objetivos e acionáveis, focando em decisões e encaminhamentos. "
        "Nunca inventa informações — baseia-se exclusivamente no conteúdo fornecido."
    )
    agenda_section = f"\n## ORDEM DO DIA (pauta da reunião)\n{agenda_text}\n" if agenda_text else ""
    user = f"""A seguir você recebe informações para redigir um resumo executivo de reunião.
{agenda_section}
## EXEMPLO DE RESUMO (use como referência de formato e estilo)
{template_text}

## TRANSCRIÇÃO DA REUNIÃO
{transcript}

## INSTRUÇÃO
Redija o resumo executivo desta reunião no mesmo estilo e estrutura do exemplo acima.
Para cada item da pauta inclua: o que foi discutido, a decisão tomada (aprovado/reprovado/adiado) e os encaminhamentos.
Ao final, inclua uma seção ## Próximos Passos com todos os encaminhamentos consolidados.
Seja conciso — o resumo deve caber em 1-2 páginas.

Use APENAS os seguintes elementos Markdown:
- `# Título`, `## Seção`, `### Subseção` para hierarquia de seções
- `**texto**` para negrito (decisões, valores, nomes relevantes)
- `- item` para listas com marcadores
- `1. item` para listas numeradas
Não use tabelas, HTML, blocos de código, itálico ou qualquer outro elemento."""
    return system, user


# ─────────────────────────────────────────────
# CLI
# ─────────────────────────────────────────────

def _parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Gera ata e resumo .docx a partir de transcrição de reunião via OpenRouter.",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=(
            "Exemplos:\n"
            "  # Geração completa (chama a API)\n"
            "  uv run generate-docs.py --transcript output/audio.txt \\\n"
            "    --template-ata input/ata.docx --template-resumo input/resumo.docx \\\n"
            "    --description 'assembleia-maio'\n\n"
            "  # Re-renderizar DOCX sem chamar a API (usa cache do último run)\n"
            "  uv run generate-docs.py --transcript output/audio.txt \\\n"
            "    --template-ata input/ata.docx --template-resumo input/resumo.docx \\\n"
            "    --description 'assembleia-maio' --use-cached\n\n"
            "Timbrado: coloque input/timbre.png para substituição automática do logo no cabeçalho."
        ),
    )
    parser.add_argument("--transcript", required=True, type=Path, help="Arquivo .txt com a transcrição")
    parser.add_argument("--agenda", required=False, type=Path, default=None, help="Arquivo PDF com a ordem do dia (opcional)")
    parser.add_argument("--template-ata", required=True, type=Path, help="Template .docx de ata")
    parser.add_argument("--template-resumo", required=True, type=Path, help="Template .docx de resumo")
    parser.add_argument("--description", required=True, help="Descrição para nomear os arquivos de saída")
    parser.add_argument(
        "--letterhead",
        required=False,
        type=Path,
        default=None,
        help="Imagem PNG/JPG do timbrado (padrão: input/timbre.png se existir)",
    )
    parser.add_argument(
        "--use-cached",
        action="store_true",
        help=(
            "Pula a chamada à API e re-renderiza os .docx usando o Markdown salvo da última execução. "
            "Útil para testar formatação sem custo adicional de API."
        ),
    )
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
    print("\r", end="", flush=True)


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

    # Ensure canonical templates are present locally (downloads from S3 if missing)
    ensure_templates()

    for path, label in [
        (args.transcript, "transcrição"),
        (args.template_ata, "template ata"),
        (args.template_resumo, "template resumo"),
    ]:
        if not path.exists():
            print(f"Erro: arquivo de {label} não encontrado: {path}", file=sys.stderr)
            sys.exit(1)
    if args.agenda is not None and not args.agenda.exists():
        print(f"Erro: arquivo de agenda PDF não encontrado: {args.agenda}", file=sys.stderr)
        sys.exit(1)

    letterhead_path: Path | None = args.letterhead
    if letterhead_path is None:
        candidate = Path("input/timbre.png")
        if candidate.exists():
            letterhead_path = candidate

    today = date.today()
    ata_filename = make_filename(args.description, today, "ata", "docx")
    resumo_filename = make_filename(args.description, today, "resumo", "docx")
    output_dir = Path("output")
    ata_path = output_dir / ata_filename
    resumo_path = output_dir / resumo_filename

    # Cache paths — same stem as the .docx output but .md extension
    ata_md_path = ata_path.with_suffix(".md")
    resumo_md_path = resumo_path.with_suffix(".md")

    total_start = time.time()

    mode_label = "[CACHE — sem chamada de API]" if args.use_cached else "[API]"
    print("════════════════════════════════════════════")
    print(f"  Geração de Documentos  {mode_label}")
    print("════════════════════════════════════════════")
    print(f"  Transcrição : {args.transcript}")
    print(f"  Agenda      : {args.agenda or '(não fornecida)'}")
    print(f"  Timbrado    : {letterhead_path or '(não fornecido)'}")
    print(f"  Modelo      : {MODEL}")
    print(f"  Ata saída   : {ata_path}")
    print(f"  Resumo saída: {resumo_path}")
    print("════════════════════════════════════════════")

    if args.use_cached:
        # ── Re-render mode: load markdown from cache, skip API ──────────────
        for md_path, label in [(ata_md_path, "ata"), (resumo_md_path, "resumo")]:
            if not md_path.exists():
                print(
                    f"Erro: cache não encontrado para {label}: {md_path}\n"
                    "Execute sem --use-cached primeiro para gerar o cache.",
                    file=sys.stderr,
                )
                sys.exit(1)

        print("\n▶ [1/2] Lendo Markdown em cache...")
        ata_content = ata_md_path.read_text(encoding="utf-8")
        resumo_content = resumo_md_path.read_text(encoding="utf-8")
        print(f"  ✓ Ata: {len(ata_content.split()):,} palavras · Resumo: {len(resumo_content.split()):,} palavras")

        print("▶ [2/2] Renderizando .docx...")
        clone_template_with_content(args.template_ata, ata_content, ata_path, letterhead_path)
        print(f"  ✓ {ata_path}")
        clone_template_with_content(args.template_resumo, resumo_content, resumo_path, letterhead_path)
        print(f"  ✓ {resumo_path}")

    else:
        # ── Full mode: call API, save cache, render ──────────────────────────
        api_key = get_api_key()

        print("\n▶ [1/5] Lendo transcrição...")
        t0 = time.time()
        transcript = args.transcript.read_text(encoding="utf-8")
        size_kb = args.transcript.stat().st_size / 1024
        print(f"  ✓ {size_kb:.0f} KB · {len(transcript.split()):,} palavras ({_fmt_elapsed(time.time() - t0)})")

        if args.agenda is not None:
            print("▶ [2/5] Extraindo texto da agenda PDF...")
            t0 = time.time()
            agenda_text = extract_pdf_text(args.agenda)
            print(f"  ✓ {len(agenda_text)} caracteres extraídos ({_fmt_elapsed(time.time() - t0)})")
        else:
            print("▶ [2/5] Agenda PDF não fornecida — prosseguindo sem pauta")
            agenda_text = ""

        print("▶ [3/5] Lendo templates de referência...")
        t0 = time.time()
        template_ata_text = extract_docx_text(args.template_ata)
        template_resumo_text = extract_docx_text(args.template_resumo)
        print(f"  ✓ Ata: {len(template_ata_text)} chars · Resumo: {len(template_resumo_text)} chars ({_fmt_elapsed(time.time() - t0)})")

        print("▶ [4/5] Gerando ata via OpenRouter...")
        system_ata, user_ata = build_ata_prompt(agenda_text, template_ata_text, transcript)
        ata_content, elapsed = _with_spinner(
            "Aguardando resposta da API",
            lambda: call_openrouter(system_ata, user_ata, api_key),
        )
        print(f"  ✓ Ata gerada · {len(ata_content.split()):,} palavras ({_fmt_elapsed(elapsed)})")
        ata_md_path.write_text(ata_content, encoding="utf-8")
        print(f"  ✓ Cache salvo: {ata_md_path}")

        print("  Renderizando ata.docx...")
        clone_template_with_content(args.template_ata, ata_content, ata_path, letterhead_path)
        print(f"  ✓ {ata_path}")

        print("▶ [5/5] Gerando resumo via OpenRouter...")
        system_resumo, user_resumo = build_resumo_prompt(agenda_text, template_resumo_text, transcript)
        resumo_content, elapsed = _with_spinner(
            "Aguardando resposta da API",
            lambda: call_openrouter(system_resumo, user_resumo, api_key),
        )
        print(f"  ✓ Resumo gerado · {len(resumo_content.split()):,} palavras ({_fmt_elapsed(elapsed)})")
        resumo_md_path.write_text(resumo_content, encoding="utf-8")
        print(f"  ✓ Cache salvo: {resumo_md_path}")

        print("  Renderizando resumo.docx...")
        clone_template_with_content(args.template_resumo, resumo_content, resumo_path, letterhead_path)
        print(f"  ✓ {resumo_path}")

    total = _fmt_elapsed(time.time() - total_start)
    print("\n════════════════════════════════════════════")
    print(f"  Concluído em {total}")
    print(f"  Ata    : {ata_path.resolve()}")
    print(f"  Resumo : {resumo_path.resolve()}")
    if not args.use_cached:
        print(f"  (para re-renderizar sem API: adicione --use-cached)")
    print("════════════════════════════════════════════")


if __name__ == "__main__":
    main()
