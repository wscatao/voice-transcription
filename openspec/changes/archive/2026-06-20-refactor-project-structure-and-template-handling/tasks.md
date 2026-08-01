## 1. Migração de arquivos e pastas

- [x] 1.1 Criar diretórios `input/audio/`, `input/context/`, `images/` e `templates/`
- [x] 1.2 Mover `input/timbre.png` para `images/timbre.png`
- [x] 1.3 Adicionar subcomando `extract-text` ao `manage-templates.py` (extrai texto dos `.docx` originais e salva em `templates/*.txt`)
- [x] 1.4 Executar `uv run manage-templates.py extract-text` para gerar `templates/ata_exemplo.txt` e `templates/resumo_exemplo.txt`
- [x] 1.5 Verificar conteúdo dos `.txt` gerados e ajustar manualmente se necessário

## 2. Refatorar `manage-templates.py`

- [x] 2.1 Atualizar `TEMPLATE_FILES` para refletir os novos caminhos e arquivos (`.txt` + `images/timbre.png`; remover os `.docx`)
- [x] 2.2 Atualizar mensagens e descrições dos subcomandos `upload`, `download`, `list` para os novos caminhos
- [x] 2.3 Garantir que `download` cria `templates/` e `images/` se não existirem

## 3. Refatorar `generate-docs.py`

- [x] 3.1 Atualizar `TEMPLATE_FILES` com os novos caminhos (`templates/*.txt`, `images/timbre.png`)
- [x] 3.2 Adicionar constantes `ATA_EXEMPLO_PATH` e `RESUMO_EXEMPLO_PATH`
- [x] 3.3 Remover argumentos `--template-ata` e `--template-resumo` do parser
- [x] 3.4 Substituir chamadas a `extract_docx_text(args.template_ata/resumo)` por `ATA_EXEMPLO_PATH.read_text()` / `RESUMO_EXEMPLO_PATH.read_text()`
- [x] 3.5 Renomear `_prepare_reference_doc` para remover o parâmetro `template_path` (usar `Document()` em branco)
- [x] 3.6 Substituir `_replace_header_image()` por `_add_header_image()` que cria o header do zero
- [x] 3.7 Atualizar `clone_template_with_content` para remover o parâmetro `template_path`
- [x] 3.8 Alterar `--agenda` para aceitar pasta (default `input/context/`)
- [x] 3.9 Implementar `load_context_folder(folder: Path) -> str` (PDF + .txt/.md, ordem alfabética, pasta ausente/vazia retorna `""`)
- [x] 3.10 Atualizar `LETTERHEAD_DEFAULT` para `Path("images/timbre.png")`
- [x] 3.11 Atualizar `ensure_templates()` para usar os novos `TEMPLATE_FILES`
- [x] 3.12 Atualizar exibição de progresso (step [2/5] "Agenda PDF" → "Carregando contexto")

## 4. Atualizar `generate-docs.sh`

- [x] 4.1 Remover flags `--template-ata` e `--template-resumo` da invocação do `generate-docs.py`
- [x] 4.2 Atualizar help/comentários com a nova estrutura de pastas

## 5. Atualizar documentação

- [x] 5.1 Atualizar `CLAUDE.md`: estrutura de pastas, exemplos de comandos e paths de template
- [x] 5.2 Atualizar `README.md`: mesmas seções

## 6. Verificação

- [x] 6.1 Rodar `uv run ruff check generate-docs.py manage-templates.py` e corrigir erros de lint
- [x] 6.2 Testar geração completa: `uv run generate-docs.py --transcript output/<transcricao>.txt --description "teste-refactor"`
- [x] 6.3 Confirmar que pasta `input/context/` vazia não gera erro (agenda_text == "")
- [x] 6.4 Confirmar que o `.docx` gerado tem header com timbre (`images/timbre.png`)
- [x] 6.5 Testar `uv run manage-templates.py list` e `upload` com os novos TEMPLATE_FILES
