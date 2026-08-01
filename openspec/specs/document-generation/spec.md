# document-generation Specification

## Purpose
TBD - created by archiving change pipeline-upload-e-geracao-documentos. Update Purpose after archive.
## Requirements
### Requirement: Leitura da transcrição e contexto da reunião
O `generate-docs.py` SHALL aceitar uma transcrição `.txt` e uma **pasta de contexto** opcional como entradas, extraindo e concatenando o texto de todos os arquivos suportados encontrados na pasta antes de chamar a API.

#### Scenario: Carregamento de múltiplos arquivos da pasta de contexto
- **WHEN** a pasta `input/context/` (ou caminho passado via `--agenda`) existe e contém arquivos PDF e/ou `.txt`
- **THEN** o sistema SHALL extrair o texto de todos os PDFs via `pypdf` e ler todos os `.txt` e `.md` diretamente
- **THEN** o sistema SHALL concatenar os textos em ordem alfabética de nome de arquivo e usá-los como contexto da reunião

#### Scenario: Pasta de contexto ausente ou vazia
- **WHEN** a pasta de contexto não existe ou está vazia
- **THEN** o sistema SHALL prosseguir normalmente com `agenda_text = ""` — sem erro, sem aviso crítico

#### Scenario: Arquivo de entrada ausente
- **WHEN** o arquivo de transcrição não existe no caminho fornecido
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

### Requirement: Geração de .docx a partir de documento em branco com estilos hardcoded
O sistema SHALL gerar os arquivos `.docx` usando um `Document()` em branco como base para o reference-doc do pandoc, com todos os estilos definidos programaticamente via `style_config`. O header SHALL ser criado do zero com a imagem de timbre, se fornecida.

#### Scenario: Geração com timbre
- **WHEN** `images/timbre.png` (ou caminho passado via `--letterhead`) existe
- **THEN** o header do documento SHALL conter a imagem de timbre com largura de 6,24 cm
- **THEN** o body SHALL conter o conteúdo gerado pela IA com estilos Arial hardcoded

#### Scenario: Geração sem timbre
- **WHEN** nenhum arquivo de timbre está disponível
- **THEN** o header SHALL permanecer vazio e o documento SHALL ser gerado normalmente sem erro

#### Scenario: Mapeamento de Markdown para estilos Word
- **WHEN** a IA retorna conteúdo em Markdown com headers `##` e `###`
- **THEN** o sistema SHALL mapear `##` → estilo `Heading 2`, `###` → `Heading 3`, e parágrafos normais → `Normal`

### Requirement: API key via variável de ambiente
O `generate-docs.py` SHALL ler a `OPENROUTER_API_KEY` exclusivamente via variável de ambiente ou arquivo `.env`, nunca aceitá-la como argumento CLI.

#### Scenario: API key presente no ambiente
- **WHEN** `OPENROUTER_API_KEY` está definida no ambiente ou no `.env`
- **THEN** o script SHALL usá-la para autenticar as chamadas à API

#### Scenario: API key ausente
- **WHEN** `OPENROUTER_API_KEY` não está definida em nenhuma das fontes
- **THEN** o script SHALL encerrar com mensagem de erro clara solicitando que o usuário configure a variável, com exit code 1

### Requirement: Disponibilidade local dos templates garantida antes da geração
O `generate-docs.py` SHALL garantir que os arquivos de template (`templates/ata_exemplo.txt`, `templates/resumo_exemplo.txt`, `images/timbre.png`) estejam presentes localmente antes de iniciar qualquer etapa de processamento, baixando-os do S3 se necessário.

#### Scenario: Templates ausentes são baixados antes do processamento
- **WHEN** `generate-docs.py` é invocado e um ou mais arquivos de template não existem nos caminhos esperados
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

