## ADDED Requirements

### Requirement: Disponibilidade local dos templates garantida antes da geração
O `generate-docs.py` SHALL garantir que os arquivos de template estejam presentes localmente antes de iniciar qualquer etapa de processamento, baixando-os do S3 se necessário.

#### Scenario: Templates ausentes são baixados antes do processamento
- **WHEN** `generate-docs.py` é invocado e um ou mais arquivos de template não existem em `input/`
- **THEN** o sistema SHALL executar o download do S3 como primeira etapa, antes de ler a transcrição ou chamar a API
- **THEN** o fluxo SHALL prosseguir normalmente após o download bem-sucedido

#### Scenario: Falha no download não silencia o erro
- **WHEN** o download automático de templates falha (credenciais, arquivo ausente no S3, rede)
- **THEN** o sistema SHALL encerrar com mensagem de erro clara e exit code 1, sem chegar à etapa de chamada de API
