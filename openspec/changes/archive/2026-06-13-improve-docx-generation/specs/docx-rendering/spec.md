## ADDED Requirements

### Requirement: Inserção de parágrafos sem duplicação
O sistema SHALL inserir cada parágrafo exatamente uma vez no body do documento, independentemente de o estilo solicitado existir ou não no template.

#### Scenario: Estilo existe no template
- **WHEN** o código insere um parágrafo com estilo `Heading 1` e esse estilo existe no template
- **THEN** o parágrafo SHALL aparecer exatamente uma vez no documento com o estilo correto aplicado

#### Scenario: Estilo não existe no template
- **WHEN** o código insere um parágrafo com um estilo que não existe no template (ex: `"Normal"` não definido explicitamente)
- **THEN** o parágrafo SHALL aparecer exatamente uma vez no documento com o estilo padrão do Word (sem lançar exceção nem duplicar)

#### Scenario: Verificação de ausência de duplicação
- **WHEN** um documento `.docx` é gerado a partir de N linhas de conteúdo
- **THEN** o documento SHALL conter exatamente N parágrafos (tolerância: ±1 para parágrafos de espaçamento intencional)

### Requirement: Mapeamento de elementos Markdown para estilos Word
O sistema SHALL converter os elementos Markdown gerados pelo modelo para os estilos equivalentes do template, verificando a existência de cada estilo antes de aplicá-lo.

#### Scenario: Heading levels mapeados corretamente
- **WHEN** o conteúdo Markdown contém `# Título`, `## Seção` e `### Subseção`
- **THEN** o documento SHALL conter parágrafos com estilos `Heading 1`, `Heading 2` e `Heading 3` respectivamente (ou estilo padrão se o estilo não existir no template)

#### Scenario: Negrito preservado no output
- **WHEN** o conteúdo Markdown contém `**texto em negrito**`
- **THEN** o parágrafo correspondente SHALL conter um run com `bold=True` para "texto em negrito"

#### Scenario: Lista com marcadores
- **WHEN** o conteúdo Markdown contém linhas iniciando com `- ` ou `* `
- **THEN** cada item SHALL ser inserido como parágrafo com estilo `List Paragraph` (ou estilo padrão se não existir)

#### Scenario: Lista numerada
- **WHEN** o conteúdo Markdown contém linhas iniciando com `1. `, `2. ` etc.
- **THEN** cada item SHALL ser inserido como parágrafo com estilo `List Paragraph` preservando o texto do número

### Requirement: Preservação do header do template
O sistema SHALL preservar o header do template (incluindo imagens/timbrado) no documento gerado.

#### Scenario: Timbrado presente no output
- **WHEN** o template de referência contém uma imagem no header Word (`w:drawing` dentro de `w:hdr`)
- **THEN** o documento gerado SHALL conter o mesmo `headerReference` no `sectPr`, mantendo a imagem visível na impressão

#### Scenario: Contagem de drawings no header
- **WHEN** o template tem N drawings no header
- **THEN** o documento gerado SHALL ter exatamente N drawings no header
