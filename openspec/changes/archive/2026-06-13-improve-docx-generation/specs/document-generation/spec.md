## MODIFIED Requirements

### Requirement: Geração de ata via OpenRouter
O sistema SHALL fazer uma chamada à API do OpenRouter com o modelo `anthropic/claude-sonnet-4-6` para gerar o conteúdo da ata de reunião, usando o template existente como referência de formato (few-shot).

#### Scenario: Chamada bem-sucedida à API
- **WHEN** a API key é válida, a transcrição e a agenda são fornecidas
- **THEN** o sistema SHALL retornar o conteúdo da ata em Markdown estruturado, seguindo o estilo do template `ata_reuniao.docx`

#### Scenario: Falha na API (erro HTTP)
- **WHEN** a API do OpenRouter retorna erro (4xx ou 5xx)
- **THEN** o script SHALL exibir o erro HTTP e o corpo da resposta, e encerrar com exit code 1

### Requirement: Geração de resumo executivo via OpenRouter
O sistema SHALL fazer uma segunda chamada separada à API do OpenRouter com o modelo `anthropic/claude-sonnet-4-6` para gerar o resumo executivo, usando o template `resumo_reuniao.docx` como referência.

#### Scenario: Resumo gerado com estrutura executiva
- **WHEN** a API retorna o resumo
- **THEN** o conteúdo SHALL conter: data e local da reunião, tópicos da pauta, decisões tomadas por tópico, encaminhamentos e próximos passos

### Requirement: Geração de .docx clonando o template
O sistema SHALL gerar os arquivos `.docx` preservando o header (papel timbrado/logo) dos templates e preenchendo o body com o conteúdo gerado pela IA, sem duplicação de parágrafos.

#### Scenario: Preservação do papel timbrado
- **WHEN** um arquivo `.docx` é gerado
- **THEN** o header do documento SHALL ser idêntico ao do template de referência (logo, nome do condomínio, formatação)

#### Scenario: Mapeamento de Markdown para estilos Word
- **WHEN** a IA retorna conteúdo em Markdown com headers `#`, `##`, `###`, negrito `**`, listas `-` e numeradas `1.`
- **THEN** o sistema SHALL mapear cada elemento para o estilo Word correspondente disponível no template, sem duplicar parágrafos

#### Scenario: Ausência de duplicação no output
- **WHEN** a IA retorna N linhas de conteúdo
- **THEN** o documento gerado SHALL conter exatamente N parágrafos (não 2N como no bug anterior)
