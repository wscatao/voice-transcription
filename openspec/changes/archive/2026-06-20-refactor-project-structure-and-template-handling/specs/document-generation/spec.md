## MODIFIED Requirements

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

## REMOVED Requirements

### Requirement: Argumentos --template-ata e --template-resumo
**Reason**: Os caminhos dos exemplos textuais passam a ser constantes fixas no código (`templates/ata_exemplo.txt`, `templates/resumo_exemplo.txt`). Os argumentos CLI criavam confusão sobre o papel dos templates e exigiam que o usuário soubesse onde os arquivos estavam.
**Migration**: Remover `--template-ata` e `--template-resumo` de qualquer script ou invocação existente. Os arquivos `.txt` de exemplo são baixados automaticamente do S3 via `ensure_templates()` se ausentes.

## MODIFIED Requirements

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

### Requirement: Disponibilidade local dos templates garantida antes da geração
O `generate-docs.py` SHALL garantir que os arquivos de template (`templates/ata_exemplo.txt`, `templates/resumo_exemplo.txt`, `images/timbre.png`) estejam presentes localmente antes de iniciar qualquer etapa de processamento, baixando-os do S3 se necessário.

#### Scenario: Templates ausentes são baixados antes do processamento
- **WHEN** `generate-docs.py` é invocado e um ou mais arquivos de template não existem nos caminhos esperados
- **THEN** o sistema SHALL executar o download do S3 como primeira etapa, antes de ler a transcrição ou chamar a API
- **THEN** o fluxo SHALL prosseguir normalmente após o download bem-sucedido

#### Scenario: Falha no download não silencia o erro
- **WHEN** o download automático de templates falha (credenciais, arquivo ausente no S3, rede)
- **THEN** o sistema SHALL encerrar com mensagem de erro clara e exit code 1, sem chegar à etapa de chamada de API
