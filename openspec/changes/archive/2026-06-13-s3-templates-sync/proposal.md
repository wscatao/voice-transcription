## Why

Os arquivos de template (`ata_reuniao.docx`, `resumo_reuniao.docx`, `timbre.png`) ficam apenas localmente em `input/`, o que impede rodar o script de outras máquinas sem copiar os arquivos manualmente. Centralizar os templates no S3 elimina esse atrito e garante que qualquer ambiente use sempre a versão canônica.

## What Changes

- Templates são armazenados no S3 sob o prefixo `templates/` no bucket existente
- `generate-docs.py` verifica a existência local dos templates antes de rodar e faz download automático do S3 se estiverem ausentes
- Novo script `manage-templates.py` (ou flag `--upload-templates`) permite publicar templates locais no S3
- O `.gitignore` não é alterado — os arquivos `input/*.docx` e `input/timbre.png` continuam podendo ser rastreados localmente, mas o S3 é a fonte de verdade

## Capabilities

### New Capabilities

- `template-s3-sync`: download automático dos templates do S3 quando ausentes localmente; upload dos templates locais para o S3

### Modified Capabilities

- `document-generation`: passa a depender dos templates estarem disponíveis localmente (baixando do S3 se necessário) antes de chamar a API

## Impact

- `generate-docs.py`: adiciona etapa de verificação/download de templates antes da geração
- Novo utilitário para upload de templates para o S3
- Dependência implícita no bucket S3 existente (`voice-transcription-adcond-2026`) e nas credenciais AWS já configuradas
