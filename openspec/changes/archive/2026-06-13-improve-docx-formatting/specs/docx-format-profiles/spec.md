## ADDED Requirements

### Requirement: Extração de perfis de formato do template
O sistema SHALL extrair perfis de formato diretamente dos parágrafos do template, copiando os elementos XML `w:pPr` e `w:rPr` em vez de usar estilos nomeados do Word.

#### Scenario: Perfil TÍTULO extraído corretamente
- **WHEN** o template `ata_reuniao.docx` é aberto
- **THEN** o perfil TÍTULO SHALL corresponder ao parágrafo com Arial 13pt, bold, centralizado, space_before≈16pt

#### Scenario: Perfil SEÇÃO extraído corretamente
- **WHEN** o template é aberto
- **THEN** o perfil SEÇÃO SHALL corresponder ao parágrafo com Arial 11pt, bold, space_before≈14pt, space_after≈7pt

#### Scenario: Perfil CORPO extraído corretamente
- **WHEN** o template é aberto
- **THEN** o perfil CORPO SHALL corresponder ao parágrafo com Arial 11pt, sem negrito, alinhamento JUSTIFY, space_before≈5pt

#### Scenario: Perfil LISTA extraído corretamente
- **WHEN** o template é aberto
- **THEN** o perfil LISTA SHALL corresponder ao parágrafo com Arial 11pt, sem negrito, alinhamento JUSTIFY, cor #333333, space_before≈4pt

### Requirement: Aplicação de perfil por cópia de XML
O sistema SHALL aplicar o perfil de formato a cada parágrafo gerado copiando (deepcopy) o XML `w:pPr` do parágrafo-modelo para o parágrafo de destino.

#### Scenario: Fonte e tamanho corretos no parágrafo gerado
- **WHEN** um parágrafo com perfil CORPO é inserido no documento gerado
- **THEN** o parágrafo SHALL ter font=Arial, size=11pt, alinhamento JUSTIFY — idêntico ao template

#### Scenario: Cor de texto preservada
- **WHEN** um parágrafo com perfil LISTA é inserido
- **THEN** o texto SHALL ter cor #333333 — idêntico ao template

#### Scenario: Espaçamento correto entre parágrafos
- **WHEN** dois parágrafos CORPO são inseridos em sequência
- **THEN** cada um SHALL ter space_before=5pt e space_after=5pt — sem colapso de espaçamento

### Requirement: Negrito inline com herança de fonte do perfil
O sistema SHALL renderizar trechos `**texto**` com bold=True mas mantendo a fonte, tamanho e cor do perfil do parágrafo.

#### Scenario: Run em negrito herda fonte do parágrafo
- **WHEN** o conteúdo contém `A reunião foi presidida por **Maria Silva**`
- **THEN** "Maria Silva" SHALL ser bold=True com font=Arial e size=11pt (herdado do perfil CORPO)

#### Scenario: Run normal não tem bold
- **WHEN** o conteúdo contém texto sem marcadores `**`
- **THEN** o run SHALL ter bold=None (herda do perfil)
