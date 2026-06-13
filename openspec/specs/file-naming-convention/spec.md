# file-naming-convention Specification

## Purpose
TBD - created by archiving change pipeline-upload-e-geracao-documentos. Update Purpose after archive.
## Requirements
### Requirement: Nomenclatura padronizada com data e descrição
Todos os arquivos gerados pelo pipeline SHALL seguir o padrão `YYYYMMDD-<description>-<tipo>.<ext>`, onde `YYYYMMDD` é a data local de execução e `<description>` é fornecida pelo usuário via `--description`.

#### Scenario: Normalização da description
- **WHEN** o usuário passa `--description "Assembleia Geral Abril/2026"`
- **THEN** o sistema SHALL normalizar para `assembleia-geral-abril-2026` (lowercase, espaços e caracteres especiais → hífens, hífens duplicados removidos)

#### Scenario: Nomenclatura do áudio no S3
- **WHEN** o áudio `audio.m4a` é enviado com `--description "assembleia-abril"` em 2026-05-14
- **THEN** a chave S3 SHALL ser `input/20260514-assembleia-abril.m4a`

#### Scenario: Nomenclatura da transcrição
- **WHEN** a EC2 conclui a transcrição
- **THEN** o arquivo SHALL ser salvo como `output/20260514-assembleia-abril-transcricao.txt` tanto no S3 quanto localmente

#### Scenario: Nomenclatura dos documentos gerados
- **WHEN** o `generate-docs.py` é executado
- **THEN** os arquivos de saída SHALL ser `output/20260514-assembleia-abril-ata.docx` e `output/20260514-assembleia-abril-resumo.docx`

### Requirement: Description obrigatória via argumento CLI
O `transcribe-aws.sh` SHALL exigir o argumento `--description` e encerrar com erro explicativo se não for fornecido.

#### Scenario: Execução sem --description
- **WHEN** `transcribe-aws.sh` é chamado sem `--description`
- **THEN** o script SHALL exibir a mensagem de uso e encerrar com exit code 1

