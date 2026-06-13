## Why

O documento `.docx` gerado tem formatação profissional inaceitável: títulos em azul com tamanho errado, sem espaçamento entre parágrafos, sem alinhamento justificado e sem bloco de assinaturas ao final. A causa raiz é que o script aplica estilos nomeados do Word (Heading 1/2/3) enquanto o template usa formatação direta em cada parágrafo — os dois não são compatíveis. Diagnosticado comparando o XML de pPr+rPr do template com o documento gerado.

## What Changes

- Substituir a abordagem de "estilos nomeados" por "perfis de formato" extraídos diretamente do template: cada perfil copia o XML de pPr (parágrafo) e rPr (fonte) de um parágrafo-modelo do template
- Mapear elementos Markdown para os perfis corretos: `#` → TÍTULO, `##/###` → SEÇÃO, texto → CORPO, listas → LISTA
- Instruir o modelo a gerar um bloco de assinaturas ao final da ata (`--- assinatura ---`) e o script renderizá-lo com linha horizontal + nome + cargo centralizados
- Remover dependência de estilos nomeados (`Heading 1`, `Heading 2`, `List Paragraph`) do pipeline de renderização

## Capabilities

### New Capabilities

- `docx-format-profiles`: Extração de perfis de formato do template e aplicação fiel no documento gerado — garante que fonte, tamanho, espaçamento, cor e alinhamento sejam idênticos ao template
- `signature-block`: Renderização de bloco de assinaturas ao final da ata com linha horizontal, nome e cargo centralizados

### Modified Capabilities

- `docx-rendering`: O mapeamento Markdown → Word muda de "aplicar estilo nomeado" para "copiar perfil de formato do template" — os requisitos de fidelidade visual são mais rigorosos

## Impact

- `generate-docs.py`: funções `_fill_from_markdown`, `_add_paragraph`, `_add_runs`, `clone_template_with_content` — reescritas para usar perfis
- `build_ata_prompt`: instrução adicional para gerar bloco de assinaturas
- Sem novas dependências externas — usa apenas `python-docx` e `copy.deepcopy` do XML
