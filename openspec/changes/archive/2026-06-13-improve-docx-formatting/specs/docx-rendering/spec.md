## MODIFIED Requirements

### Requirement: Mapeamento de elementos Markdown para perfis de formato
O sistema SHALL converter os elementos Markdown gerados pelo modelo para os perfis de formato extraídos do template, sem usar estilos nomeados do Word.

#### Scenario: `#` mapeado para perfil TÍTULO
- **WHEN** o conteúdo Markdown contém `# Texto`
- **THEN** o parágrafo SHALL ter o perfil TÍTULO aplicado (Arial 13pt, bold, centralizado) — e NÃO o estilo nomeado "Heading 1" do Word

#### Scenario: `##` e `###` mapeados para perfil SEÇÃO
- **WHEN** o conteúdo Markdown contém `## Texto` ou `### Texto`
- **THEN** o parágrafo SHALL ter o perfil SEÇÃO aplicado (Arial 11pt, bold, space_before=14pt)

#### Scenario: Texto normal mapeado para perfil CORPO
- **WHEN** o conteúdo Markdown contém uma linha sem prefixo especial
- **THEN** o parágrafo SHALL ter o perfil CORPO aplicado (Arial 11pt, JUSTIFY, space_before=5pt)

#### Scenario: Listas mapeadas para perfil LISTA
- **WHEN** o conteúdo Markdown contém linhas com `- `, `* ` ou `N. `
- **THEN** cada item SHALL ter o perfil LISTA aplicado (Arial 11pt, JUSTIFY, cor #333333, space_before=4pt)

#### Scenario: Negrito inline com fonte do perfil
- **WHEN** o conteúdo contém `**texto**`
- **THEN** "texto" SHALL ser bold=True com font=Arial e size herdado do perfil do parágrafo — sem aplicar o estilo padrão Word para negrito

### Requirement: Inserção de parágrafos sem duplicação
O sistema SHALL inserir cada parágrafo exatamente uma vez no body do documento.

#### Scenario: Parágrafo inserido uma única vez
- **WHEN** o código insere um parágrafo com perfil CORPO
- **THEN** o parágrafo SHALL aparecer exatamente uma vez no documento

#### Scenario: Contagem de parágrafos
- **WHEN** um documento `.docx` é gerado a partir de N linhas de conteúdo
- **THEN** o documento SHALL conter exatamente N parágrafos de conteúdo (tolerância: ±blocos de assinatura gerados)

### Requirement: Preservação do header do template
O sistema SHALL preservar o header do template (timbrado/imagem) no documento gerado.

#### Scenario: Timbrado presente no output
- **WHEN** o template de referência contém uma imagem no header Word
- **THEN** o documento gerado SHALL conter o mesmo `headerReference` no `sectPr`, mantendo a imagem visível na impressão

### Requirement: Ausência de estilos nomeados do Word no pipeline
O sistema SHALL NOT usar `doc.styles["Heading 1"]`, `doc.styles["Heading 2"]`, `doc.styles["Heading 3"]` ou `doc.styles["List Paragraph"]` no pipeline de renderização de conteúdo gerado.

#### Scenario: Nenhuma referência a Heading 1 no output
- **WHEN** o documento gerado é inspecionado via python-docx
- **THEN** nenhum parágrafo de conteúdo SHALL ter `style.name == "Heading 1"` (o formato vem do perfil XML, não do estilo nomeado)
