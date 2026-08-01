# Design: refactor-project-structure-and-template-handling

## Nova estrutura de diretórios

```
voice_transcription/
├── input/
│   ├── audio/        ← áudios de reunião (.m4a, .mp3, .wav, etc.)
│   └── context/      ← documentos de pauta/referência (PDF, .txt, .md)
├── images/           ← ativos estáticos entre reuniões (timbre.png)
├── templates/        ← exemplos textuais para o prompt da IA
│   ├── ata_exemplo.txt
│   └── resumo_exemplo.txt
├── output/           ← .docx e .txt gerados (sem mudança)
└── ...
```

---

## Mudança 1 — Texto de exemplo via .txt

### Motivação
`extract_docx_text()` converte `.docx` em string plana para usar como few-shot no prompt. Esse papel não requer Word — um `.txt` pré-extraído é suficiente, mais simples de editar e não precisa de `python-docx` para leitura.

### Constantes novas em `generate-docs.py`

```python
ATA_EXEMPLO_PATH    = Path("templates/ata_exemplo.txt")
RESUMO_EXEMPLO_PATH = Path("templates/resumo_exemplo.txt")
```

### Remoção de args CLI
`--template-ata` e `--template-resumo` são removidos. Os caminhos são fixos. Isso simplifica o uso e elimina a confusão sobre o que esses args significavam.

### Substituição no carregamento
```python
# ANTES
template_ata_text = extract_docx_text(args.template_ata)

# DEPOIS
template_ata_text = ATA_EXEMPLO_PATH.read_text(encoding="utf-8")
```

### TEMPLATE_FILES atualizado
```python
TEMPLATE_FILES: list[tuple[Path, str]] = [
    (Path("templates/ata_exemplo.txt"),    "templates/ata_exemplo.txt"),
    (Path("templates/resumo_exemplo.txt"), "templates/resumo_exemplo.txt"),
    (Path("images/timbre.png"),            "templates/timbre.png"),
]
```

### `ensure_templates()` sem mudança de lógica
A função já itera `TEMPLATE_FILES` e baixa os ausentes — só o conteúdo da lista muda.

### Migração única: subcomando `extract-text` em `manage-templates.py`

```python
# manage-templates.py — novo subcomando
def cmd_extract_text() -> None:
    """Extract text from legacy .docx templates and save as .txt in templates/."""
    mapping = [
        (Path("input/ata_reuniao.docx"),    Path("templates/ata_exemplo.txt")),
        (Path("input/resumo_reuniao.docx"), Path("templates/resumo_exemplo.txt")),
    ]
    Path("templates").mkdir(exist_ok=True)
    for docx_path, txt_path in mapping:
        if not docx_path.exists():
            print(f"  Aviso: {docx_path} não encontrado — pulando", file=sys.stderr)
            continue
        text = extract_docx_text(docx_path)   # função já existente em generate-docs.py
        txt_path.write_text(text, encoding="utf-8")
        print(f"  ✓ {txt_path} ({len(text)} chars)")
```

Executado uma única vez pelo desenvolvedor. Os `.txt` resultantes são commitados e/ou enviados ao S3 via `manage-templates.py upload`.

---

## Mudança 2 — Reference-doc do pandoc em branco

### Motivação
`_prepare_reference_doc()` carrega o `.docx` original apenas para herdar estilos — mas todos os estilos relevantes são sobrescritos via `style_config` hardcoded. Logo, o documento de origem não contribui com nada além de potencial ruído de formatação. Um `Document()` em branco é mais previsível.

### `_prepare_reference_doc` atualizado

```python
def _prepare_reference_doc(
    output_path: Path,
    letterhead_path: Path | None = None,
) -> None:
    doc = Document()   # documento em branco — sem herança do .docx original
    # ... style_config hardcoded idêntico ao atual ...
    if letterhead_path is not None and letterhead_path.exists():
        _add_header_image(doc, letterhead_path)
    doc.save(str(output_path))
```

A assinatura perde `template_path` — callers em `clone_template_with_content` passam a não receber mais `template_path` como dependência.

### `_add_header_image` — criar header do zero

Substitui `_replace_header_image` (que procurava um `<w:drawing>` existente):

```python
def _add_header_image(doc: Document, letterhead_path: Path) -> None:
    header = doc.sections[0].header
    for p in list(header.paragraphs):
        p.clear()
    para = header.paragraphs[0] if header.paragraphs else header.add_paragraph()
    run = para.add_run()
    run.add_picture(str(letterhead_path), width=Cm(LETTERHEAD_WIDTH_CM))
    log.info("letterhead adicionado ao header", path=str(letterhead_path))
```

Se `letterhead_path` é `None` — header fica em branco, sem erro.

### `clone_template_with_content` — assinatura simplificada

```python
def clone_template_with_content(
    markdown_content: str,
    output_path: Path,
    letterhead_path: Path | None = None,
) -> None:
    # template_path removido — não é mais necessário
```

---

## Mudança 3 — Estrutura de pastas e contexto como pasta

### `--agenda` → pasta `input/context/`

O argumento `--agenda` passa a receber um diretório:

```python
parser.add_argument(
    "--agenda",
    type=Path,
    default=Path("input/context"),
    help="Pasta com arquivos de contexto da reunião (PDF, .txt). Padrão: input/context/",
)
```

Nova função de carregamento:

```python
def load_context_folder(folder: Path) -> str:
    if not folder.exists() or not folder.is_dir():
        return ""
    texts: list[str] = []
    for f in sorted(folder.iterdir()):
        if f.suffix.lower() == ".pdf":
            texts.append(extract_pdf_text(f))
        elif f.suffix.lower() in (".txt", ".md"):
            texts.append(f.read_text(encoding="utf-8"))
    return "\n\n".join(texts)
```

Se a pasta não existe ou está vazia → `agenda_text = ""` — comportamento idêntico ao `--agenda` ausente atualmente.

### `--letterhead` default atualizado

```python
LETTERHEAD_DEFAULT = Path("images/timbre.png")

parser.add_argument(
    "--letterhead",
    type=Path,
    default=None,   # default resolvido em runtime
    ...
)

# Em main():
if letterhead_path is None:
    letterhead_path = LETTERHEAD_DEFAULT if LETTERHEAD_DEFAULT.exists() else None
```

### `manage-templates.py` — TEMPLATE_FILES

```python
TEMPLATE_FILES: list[tuple[Path, str]] = [
    (Path("templates/ata_exemplo.txt"),    "templates/ata_exemplo.txt"),
    (Path("templates/resumo_exemplo.txt"), "templates/resumo_exemplo.txt"),
    (Path("images/timbre.png"),            "templates/timbre.png"),
]
```

### Criação das pastas vazias

```bash
mkdir -p input/audio input/context images templates
mv input/timbre.png images/timbre.png
```

Os `.docx` em `input/` podem ser mantidos localmente para referência histórica, mas não são mais lidos em runtime — podem ser removidos após a migração.

---

## Impacto em outros scripts

| Script | Mudança |
|--------|---------|
| `transcribe.py` | Nenhuma mudança de código — apenas documentação/convenção de usar `input/audio/` |
| `transcribe-aws.sh` | Nenhuma mudança — aceita path arbitrário como argumento |
| `upload_s3.py` | Nenhuma mudança |
| `generate-docs.sh` | Remover `--template-ata` e `--template-resumo` dos args |
| `CLAUDE.md` / `README.md` | Atualizar exemplos e descrição da estrutura de pastas |

---

## Compatibilidade com `--use-cached`

Nenhuma mudança — o cache continua em `output/<stem>.md`, independente dos templates.
