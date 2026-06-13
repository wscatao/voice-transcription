# ec2-progress-monitoring Specification

## Purpose
TBD - created by archiving change pipeline-upload-e-geracao-documentos. Update Purpose after archive.
## Requirements
### Requirement: EC2 escreve status de progresso no S3
Durante a transcrição, a instância EC2 SHALL escrever um arquivo JSON de status no S3 a cada 30 segundos, contendo o progresso atual.

#### Scenario: Escrita do status inicial
- **WHEN** o `user_data` inicia na EC2
- **THEN** SHALL escrever imediatamente `status/<YYYYMMDD-description>.json` com `{"phase": "starting"}` antes de iniciar a transcrição

#### Scenario: Escrita de status durante transcrição
- **WHEN** a transcrição está em andamento
- **THEN** o JSON SHALL conter os campos: `phase`, `progress_pct`, `elapsed_sec`, `eta_sec`, `last_segment`, `speed_factor`

#### Scenario: Escrita do status de conclusão
- **WHEN** a transcrição termina com sucesso
- **THEN** SHALL escrever `{"phase": "done", "progress_pct": 100}` no S3 antes do shutdown

### Requirement: Script local faz polling do status e exibe progresso
O `transcribe-aws.sh` SHALL monitorar o arquivo de status no S3 e exibir o progresso da EC2 no terminal do usuário sem exigir conexão SSM.

#### Scenario: Exibição do progresso durante transcrição
- **WHEN** o arquivo de status está disponível no S3 e `phase` é `"transcribing"`
- **THEN** o terminal SHALL exibir: porcentagem, ETA estimado, velocidade (Nx real-time) e o último segmento transcrito

#### Scenario: Ausência do arquivo de status
- **WHEN** o arquivo de status ainda não existe no S3 (EC2 ainda inicializando)
- **THEN** o script SHALL exibir "Aguardando EC2 inicializar..." e continuar o polling a cada 30 s

#### Scenario: Detecção de conclusão
- **WHEN** o JSON de status contém `"phase": "done"` ou a instância EC2 entra em estado `terminated`
- **THEN** o polling SHALL encerrar e o script SHALL prosseguir para o download

