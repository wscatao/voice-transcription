# document-generation Specification

## Purpose
TBD - created by archiving change pipeline-upload-e-geracao-documentos. Update Purpose after archive.
## Requirements
### Requirement: Leitura da transcrição e agenda PDF
O `generate-docs.py` SHALL aceitar uma transcrição `.txt` e uma agenda em formato PDF como entradas, extraindo o texto de ambos antes de chamar a API.

#### Scenario: Extração de texto do PDF
- **WHEN** um arquivo PDF de agenda é fornecido via `--agenda`
- **THEN** o sistema SHALL extrair o texto completo do PDF via `pypdf` e usá-lo como contexto da reunião

#### Scenario: Arquivo de entrada ausente
- **WHEN** o arquivo de transcrição ou o PDF de agenda não existe no caminho fornecido
- **THEN** o script SHALL encerrar com mensagem de erro clara e exit code 1

### Requirement: Geração de ata via OpenRouter
O sistema SHALL fazer uma chamada à API do OpenRouter com o modelo `google/gemini-2.0-flash-lite-001` para gerar o conteúdo da ata de reunião, usando o template existente como referência de formato (few-shot).

#### Scenario: Chamada bem-sucedida à API
- **WHEN** a API key é válida, a transcrição e a agenda são fornecidas
- **THEN** o sistema SHALL retornar o conteúdo da ata em Markdown estruturado, seguindo o estilo do template `ata_reuniao.docx`

#### Scenario: Falha na API (erro HTTP)
- **WHEN** a API do OpenRouter retorna erro (4xx ou 5xx)
- **THEN** o script SHALL exibir o erro HTTP e o corpo da resposta, e encerrar com exit code 1

### Requirement: Geração de resumo executivo via OpenRouter
O sistema SHALL fazer uma segunda chamada separada à API do OpenRouter para gerar o resumo executivo, usando o template `resumo_reuniao.docx` como referência.

#### Scenario: Resumo gerado com estrutura executiva
- **WHEN** a API retorna o resumo
- **THEN** o conteúdo SHALL conter: data e local da reunião, tópicos da pauta, decisões tomadas por tópico, encaminhamentos e próximos passos

### Requirement: Geração de .docx clonando o template
O sistema SHALL gerar os arquivos `.docx` preservando o header (papel timbrado/logo) dos templates e preenchendo o body com o conteúdo gerado pela IA.

#### Scenario: Preservação do papel timbrado
- **WHEN** um arquivo `.docx` é gerado
- **THEN** o header do documento SHALL ser idêntico ao do template de referência (logo, nome do condomínio, formatação)

#### Scenario: Mapeamento de Markdown para estilos Word
- **WHEN** a IA retorna conteúdo em Markdown com headers `##` e `###`
- **THEN** o sistema SHALL mapear `##` → estilo `Heading 2`, `###` → `Heading 3`, e parágrafos normais → `Normal`

#### Scenario: Fallback para texto puro
- **WHEN** o parser de Markdown falha ao processar a resposta da IA
- **THEN** o sistema SHALL escrever o conteúdo como texto puro no body do documento e logar um aviso

### Requirement: API key via variável de ambiente
O `generate-docs.py` SHALL ler a `OPENROUTER_API_KEY` exclusivamente via variável de ambiente ou arquivo `.env`, nunca aceitá-la como argumento CLI.

#### Scenario: API key presente no ambiente
- **WHEN** `OPENROUTER_API_KEY` está definida no ambiente ou no `.env`
- **THEN** o script SHALL usá-la para autenticar as chamadas à API

#### Scenario: API key ausente
- **WHEN** `OPENROUTER_API_KEY` não está definida em nenhuma das fontes
- **THEN** o script SHALL encerrar com mensagem de erro clara solicitando que o usuário configure a variável, com exit code 1

### Requirement: Disponibilidade local dos templates garantida antes da geração
O `generate-docs.py` SHALL garantir que os arquivos de template estejam presentes localmente antes de iniciar qualquer etapa de processamento, baixando-os do S3 se necessário.

#### Scenario: Templates ausentes são baixados antes do processamento
- **WHEN** `generate-docs.py` é invocado e um ou mais arquivos de template não existem em `input/`
- **THEN** o sistema SHALL executar o download do S3 como primeira etapa, antes de ler a transcrição ou chamar a API
- **THEN** o fluxo SHALL prosseguir normalmente após o download bem-sucedido

#### Scenario: Falha no download não silencia o erro
- **WHEN** o download automático de templates falha (credenciais, arquivo ausente no S3, rede)
- **THEN** o sistema SHALL encerrar com mensagem de erro clara e exit code 1, sem chegar à etapa de chamada de API

### Requirement: Saída com nomenclatura padronizada
O `generate-docs.py` SHALL salvar os arquivos gerados em `output/` seguindo o padrão `YYYYMMDD-<description>-ata.docx` e `YYYYMMDD-<description>-resumo.docx`.

#### Scenario: Arquivos salvos no diretório output
- **WHEN** a geração conclui com sucesso
- **THEN** ambos os arquivos `.docx` SHALL estar disponíveis em `output/` com a nomenclatura correta
- **THEN** o script SHALL exibir os caminhos completos dos arquivos gerados

