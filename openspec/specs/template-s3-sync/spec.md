# template-s3-sync Specification

## Purpose
Os arquivos de template (`ata_exemplo.txt`, `resumo_exemplo.txt`, `timbre.png`) são armazenados no S3 para que qualquer máquina com credenciais AWS possa executar o pipeline sem precisar copiar manualmente os arquivos de template. O `manage-templates.py` gerencia o ciclo de vida destes templates no S3.

## Requirements

### Requirement: Templates armazenados no S3
Os arquivos de template (`ata_exemplo.txt`, `resumo_exemplo.txt`, `timbre.png`) SHALL ser publicados no S3 sob o prefixo `templates/` do bucket do projeto (`voice-transcription-adcond-2026`).

#### Scenario: Upload dos templates para o S3
- **WHEN** o usuário executa `uv run manage-templates.py upload`
- **THEN** o sistema SHALL fazer upload de `templates/ata_exemplo.txt`, `templates/resumo_exemplo.txt` e `images/timbre.png` para `s3://voice-transcription-adcond-2026/templates/`
- **THEN** o sistema SHALL exibir o progresso e confirmar cada arquivo enviado com sucesso

#### Scenario: Arquivo local ausente no upload
- **WHEN** um dos arquivos de template não existe no caminho esperado ao executar o upload
- **THEN** o sistema SHALL exibir aviso indicando o arquivo ausente e continuar o upload dos demais

### Requirement: Download automático de templates ausentes
O `generate-docs.py` SHALL verificar a existência local de `templates/ata_exemplo.txt`, `templates/resumo_exemplo.txt` e `images/timbre.png` antes de iniciar o processamento. Se algum estiver ausente, o sistema SHALL baixá-lo automaticamente do S3.

#### Scenario: Template ausente é baixado do S3
- **WHEN** `generate-docs.py` é executado e `templates/ata_exemplo.txt` não existe localmente
- **THEN** o sistema SHALL baixar o arquivo de `s3://voice-transcription-adcond-2026/templates/ata_exemplo.txt`
- **THEN** o sistema SHALL criar o diretório `templates/` se não existir
- **THEN** o sistema SHALL exibir log informando o download antes de prosseguir

#### Scenario: Templates já presentes localmente
- **WHEN** todos os arquivos de template existem nos caminhos esperados
- **THEN** o sistema SHALL prosseguir sem nenhuma chamada ao S3

#### Scenario: Credenciais AWS ausentes ao tentar download
- **WHEN** os templates estão ausentes e as credenciais AWS não estão configuradas
- **THEN** o sistema SHALL exibir mensagem de erro clara solicitando `aws configure` e encerrar com exit code 1

#### Scenario: Template ausente no S3
- **WHEN** o arquivo não existe localmente e também não está no S3
- **THEN** o sistema SHALL exibir erro indicando que o template não foi encontrado nem localmente nem no S3, e encerrar com exit code 1

### Requirement: Listagem dos templates no S3
O `manage-templates.py` SHALL oferecer um subcomando `list` que exibe os templates atualmente armazenados no S3 com nome, tamanho e data de modificação.

#### Scenario: Listagem dos templates
- **WHEN** o usuário executa `uv run manage-templates.py list`
- **THEN** o sistema SHALL listar os objetos em `s3://voice-transcription-adcond-2026/templates/` com nome, tamanho em KB e data de última modificação

### Requirement: Download forçado de templates
O `manage-templates.py` SHALL oferecer um subcomando `download` que baixa os templates do S3 para seus caminhos locais (`templates/` e `images/`), com flag `--force` para sobrescrever arquivos existentes.

#### Scenario: Download com --force sobrescreve arquivos locais
- **WHEN** o usuário executa `uv run manage-templates.py download --force`
- **THEN** o sistema SHALL baixar todos os templates do S3 para os caminhos locais correspondentes, sobrescrevendo versões existentes

### Requirement: Subcomando extract-text para migração
O `manage-templates.py` SHALL oferecer um subcomando `extract-text` que extrai o texto dos `.docx` originais (se presentes em `input/`) e salva os arquivos `.txt` em `templates/`. Esta é uma operação de migração única.

#### Scenario: Extração bem-sucedida dos .docx
- **WHEN** o usuário executa `uv run manage-templates.py extract-text` e `input/ata_reuniao.docx` e `input/resumo_reuniao.docx` existem
- **THEN** o sistema SHALL extrair o texto de cada `.docx` e salvar em `templates/ata_exemplo.txt` e `templates/resumo_exemplo.txt`
- **THEN** o sistema SHALL confirmar cada arquivo gerado com o número de caracteres extraídos

#### Scenario: .docx original ausente
- **WHEN** o subcomando `extract-text` é executado e um dos `.docx` originais não existe
- **THEN** o sistema SHALL exibir aviso informando o arquivo ausente e continuar a extração dos demais
