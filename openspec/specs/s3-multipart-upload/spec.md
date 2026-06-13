# s3-multipart-upload Specification

## Purpose
TBD - created by archiving change pipeline-upload-e-geracao-documentos. Update Purpose after archive.
## Requirements
### Requirement: Upload de áudio com multipart via boto3
O sistema SHALL realizar o upload do arquivo de áudio para o S3 utilizando multipart upload via boto3, com progress bar exibida no terminal e suporte a arquivos de qualquer tamanho.

#### Scenario: Upload de arquivo grande com progress bar
- **WHEN** o usuário executa `transcribe-aws.sh` com um arquivo de áudio
- **THEN** o sistema SHALL exibir uma progress bar com bytes enviados, porcentagem e velocidade de upload (MB/s)

#### Scenario: Upload com falha parcial e retry automático
- **WHEN** uma parte do multipart upload falha por erro de rede
- **THEN** o sistema SHALL retentar automaticamente a parte falha sem reiniciar o upload completo

#### Scenario: Upload com description na chave S3
- **WHEN** o usuário passa `--description "assembleia-abril"` e a data é 2026-05-14
- **THEN** o arquivo SHALL ser enviado para `s3://<bucket>/input/20260514-assembleia-abril.<ext>`

### Requirement: Módulo de upload reutilizável
O sistema SHALL encapsular o multipart upload em um módulo Python (`upload_s3.py`) chamável tanto pelo `transcribe-aws.sh` quanto por outros scripts futuros.

#### Scenario: Chamada do módulo via CLI
- **WHEN** `upload_s3.py` é chamado com `--file <path> --bucket <bucket> --key <key>`
- **THEN** o upload SHALL ser realizado com feedback de progresso e exit code 0 em caso de sucesso

