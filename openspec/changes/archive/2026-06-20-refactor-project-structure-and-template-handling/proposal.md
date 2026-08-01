## Why

`input/` mistura artefatos efêmeros de reunião (áudios, PDFs de pauta) com assets reutilizáveis entre reuniões (templates Word, imagem de timbre), e os `.docx` desempenham dois papéis distintos (exemplo textual para o prompt da IA e reference-doc do pandoc) quando ambos poderiam ser feitos de forma mais simples e sem acoplamento. A reorganização elimina essa confusão, reduz dependências de runtime e torna a estrutura de pastas autoexplicativa.

## What Changes

- **Estrutura de pastas**: `input/` passa a ter subpastas com responsabilidade única — `input/audio/` para áudios e `input/context/` para documentos de pauta; `images/` na raiz guarda ativos estáticos como `timbre.png`; `templates/` guarda os exemplos textuais `.txt`
- `input/ata_reuniao.docx` e `input/resumo_reuniao.docx` **não são mais necessários em runtime** — substituídos por `templates/ata_exemplo.txt` e `templates/resumo_exemplo.txt`
- Reference-doc do pandoc gerado a partir de `Document()` em branco com estilos 100% hardcoded — sem dependência do conteúdo do `.docx` original
- `_replace_header_image()` → `_add_header_image()`: em vez de substituir uma imagem existente no header, cria o header do zero
- Argumento `--agenda` de `generate-docs.py` passa a aceitar **pasta** (`input/context/`) em vez de arquivo único; todos os PDFs e `.txt` encontrados são concatenados como contexto
- Argumentos `--template-ata` e `--template-resumo` **removidos** — caminhos fixos como constantes no código
- `--letterhead` default muda de `input/timbre.png` para `images/timbre.png`
- `manage-templates.py` e `TEMPLATE_FILES` em `generate-docs.py` refletem o novo conjunto de arquivos sincronizados com S3
- Subcomando `extract-text` adicionado ao `manage-templates.py` como ferramenta de migração única

## Capabilities

### New Capabilities

- nenhuma

### Modified Capabilities

- `document-generation`: inputs mudam (`--agenda` vira pasta, `--template-ata`/`--template-resumo` removidos, caminhos de texto de exemplo fixos); reference-doc gerado de documento em branco; letterhead adicionado em header vazio em vez de substituído
- `template-s3-sync`: conjunto de arquivos gerenciados muda — remove os dois `.docx`, adiciona `templates/ata_exemplo.txt` e `templates/resumo_exemplo.txt`, caminho do timbre muda para `images/timbre.png`

## Impact

- `generate-docs.py`: refactoring principal — TEMPLATE_FILES, args CLI, funções de template e header, carregamento de contexto
- `manage-templates.py`: atualização de TEMPLATE_FILES + novo subcomando `extract-text`
- `generate-docs.sh`: remoção dos args `--template-ata` e `--template-resumo`
- `CLAUDE.md` e `README.md`: atualização dos exemplos e descrição da estrutura de pastas
- `openspec/specs/document-generation/spec.md` e `openspec/specs/template-s3-sync/spec.md`: delta nos requisitos
- Sem impacto em `transcribe.py`, `transcribe-aws.sh`, `upload_s3.py` ou infra Terraform
