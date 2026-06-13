## Context

O pipeline de geração de documentos depende de três arquivos de template em `input/`:
- `ata_reuniao.docx` — template Word da ata
- `resumo_reuniao.docx` — template Word do resumo
- `timbre.png` — logo do cabeçalho

Esses arquivos não estão no repositório git e precisam ser copiados manualmente ao rodar em uma nova máquina. O bucket S3 `voice-transcription-adcond-2026` já existe e é usado para armazenar áudios, transcrições e resultados — é natural usá-lo também para os templates.

As credenciais AWS já são necessárias para outras partes do pipeline (upload de áudio, Terraform). O `boto3` já é dependência indireta do projeto via `upload_s3.py`.

## Goals / Non-Goals

**Goals:**
- Templates armazenados em `s3://voice-transcription-adcond-2026/templates/`
- `generate-docs.py` baixa automaticamente os templates ausentes do S3 antes de rodar
- Script `manage-templates.py` permite fazer upload dos templates locais para o S3
- Funciona transparentemente: se os templates já existem localmente, nenhuma chamada S3 é feita

**Non-Goals:**
- Versionamento de templates (não há múltiplas versões no S3)
- Sincronização bidirecional automática (upload é sempre manual/explícito)
- Suporte a templates por bucket customizado via CLI (usa o bucket fixo do projeto)

## Decisions

### Prefixo S3 fixo vs configurável
**Decisão**: prefixo fixo `templates/` no bucket já existente, definido como constante em `generate-docs.py`.
**Motivo**: o bucket já é hardcoded no projeto; um prefixo fixo elimina parâmetros extras e mantém simplicidade. Se necessário no futuro, pode ser movido para variável de ambiente.

### Auto-download silencioso vs explícito
**Decisão**: auto-download silencioso — `generate-docs.py` verifica cada template e baixa automaticamente se ausente, exibindo uma linha de log informativo.
**Motivo**: o usuário não precisa saber como os templates chegaram; o comportamento esperado é "funciona em qualquer máquina". Alternativa rejeitada: exigir `--download-templates` explícito antes de rodar — cria fricção desnecessária.

### Upload: flag vs script separado
**Decisão**: script separado `manage-templates.py` com subcomandos `upload` e `list`.
**Motivo**: `generate-docs.py` é voltado a geração de documentos; misturar lógica de gerenciamento de templates polui a interface. O script separado segue o padrão de `upload_s3.py` e `transcribe.py` no projeto.

### Detecção de arquivos ausentes
**Decisão**: verificar a existência dos arquivos antes de `_parse_args()` processar os paths. Se um arquivo de template não existir localmente, tentar baixar do S3 antes de prosseguir. A verificação usa `Path.exists()`.
**Motivo**: permite que os defaults (`input/ata_reuniao.docx`, etc.) funcionem sem intervenção do usuário mesmo em ambiente limpo.

## Risks / Trade-offs

- **Credenciais AWS ausentes** → `boto3` lança `NoCredentialsError`. Mitigação: capturar e exibir mensagem clara pedindo `aws configure`.
- **Template desatualizado no S3** → se o usuário atualizar o template localmente sem fazer upload, os outros ambientes ficam com versão antiga. Mitigação: `manage-templates.py list` exibe data de modificação para facilitar verificação.
- **Download lento em conexão ruim** → os arquivos são pequenos (< 1 MB cada) e o download é rápido. Não há risco prático.
- **Arquivo local existente mas corrompido** → o sistema não valida integridade, apenas existência. Mitigação: `manage-templates.py download --force` para sobrescrever.

## Migration Plan

1. Rodar `uv run manage-templates.py upload` uma vez para publicar os templates atuais no S3
2. A partir daí, `generate-docs.py` funciona em qualquer máquina com credenciais AWS configuradas
3. Para atualizar um template: editar localmente → `uv run manage-templates.py upload`
