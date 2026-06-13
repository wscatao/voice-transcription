## Why

O `generate-docs.py` produz documentos `.docx` com texto duplicado e formatação corrompida devido a bugs confirmados no pipeline de renderização, e conteúdo de baixa qualidade por uso de um modelo sub-ótimo para documentos formais. Ambos os problemas foram diagnosticados inspecionando o arquivo gerado e o código-fonte.

## What Changes

- Trocar o modelo de `google/gemini-2.0-flash-lite-001` para `anthropic/claude-sonnet-4-6` via OpenRouter
- Corrigir bug de duplicação em `_add_paragraph`: remover try/except que causa inserção dupla de parágrafos quando o estilo falha
- Corrigir mapeamento de estilos Word: o template usa `None`, `Heading 1` e `List Paragraph` — o código tentava `"Normal"` e `"List Bullet"` que não existem no template
- Substituir `_fill_from_markdown` por conversão fiel de Markdown→Word com suporte a negrito, listas numeradas e tabelas

## Capabilities

### New Capabilities

- `docx-rendering`: Renderização confiável de Markdown em `.docx` preservando estilos do template, negrito, listas numeradas e tabelas, sem duplicação de conteúdo

### Modified Capabilities

- `document-generation`: O modelo usado para geração muda de Gemini Flash Lite para Claude Sonnet — mesma interface OpenRouter, output de qualidade significativamente superior para atas formais

## Impact

- `generate-docs.py`: funções `_add_paragraph`, `_fill_from_markdown`, `clone_template_with_content`, constante `MODEL`
- `pyproject.toml` / `uv.lock`: possível adição de dependência para conversão Markdown→Word (ex: `markdown-it-py` ou abordagem via XML direto com `python-docx`)
