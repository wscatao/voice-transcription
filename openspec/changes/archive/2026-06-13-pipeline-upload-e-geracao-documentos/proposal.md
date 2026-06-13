## Why

O pipeline atual faz upload simples de áudio via `aws s3 cp` (sem visibilidade de progresso para arquivos grandes), não tem nomenclatura padronizada para os arquivos gerados, e entrega apenas um `.txt` bruto sem nenhum pós-processamento. O objetivo é tornar o fluxo robusto para arquivos grandes, rastreável por nome/data, e capaz de gerar documentos prontos para uso (ata de reunião e resumo executivo em `.docx`) a partir da transcrição.

## What Changes

- **Multipart upload via boto3** substitui `aws s3 cp` para o envio do áudio, com progress bar real e suporte a arquivos grandes (>100 MB)
- **Nomenclatura padronizada** em todos os arquivos: `YYYYMMDD-<description>-<tipo>.<ext>` — o `--description` é passado pelo usuário na linha de comando
- **Visibilidade de progresso da EC2** sem SSM: a instância escreve um JSON de status no S3 a cada 30 s durante a transcrição; o script local faz polling e exibe progress bar com %, ETA e último segmento
- **Novo script `generate-docs.py`** para pós-processamento local:
  - Lê transcrição `.txt` + agenda/pauta em PDF (`pypdf`)
  - Usa templates `.docx` existentes (com papel timbrado) como referência de formato
  - Faz 2 chamadas ao OpenRouter (`google/gemini-2.0-flash-lite-001`) para gerar ata e resumo executivo
  - Clona header/estilos dos templates via `python-docx` e preenche com conteúdo gerado pela IA
  - Output: `YYYYMMDD-<description>-ata.docx` e `YYYYMMDD-<description>-resumo.docx`
- **API key do OpenRouter** via variável de ambiente `OPENROUTER_API_KEY` (suporte a `.env` via `python-dotenv`)
- **`.gitignore`** atualizado para proteger `.env` e `.env.*`
- **README** atualizado com o fluxo completo, novo script, configuração da API key e estrutura de templates

## Capabilities

### New Capabilities

- `s3-multipart-upload`: Upload de áudio para S3 via boto3 com multipart e progress bar
- `ec2-progress-monitoring`: Visibilidade em tempo real do progresso da transcrição na EC2 via polling de status JSON no S3
- `file-naming-convention`: Nomenclatura padronizada `YYYYMMDD-<description>-<tipo>.<ext>` para todos os arquivos gerados
- `document-generation`: Geração de ata (`.docx`) e resumo executivo (`.docx`) a partir da transcrição, agenda PDF e templates, via OpenRouter API

### Modified Capabilities

<!-- Nenhuma capability existente tem requisitos alterados — as mudanças são aditivas -->

## Impact

**Arquivos modificados:**
- `transcribe-aws.sh` — adiciona `--description`, substitui `aws s3 cp` por chamada boto3, adiciona loop de polling de status
- `terraform/transient/user_data.sh.tpl` — adiciona escrita periódica de JSON de status no S3 durante a transcrição
- `.gitignore` — adiciona `.env` e `.env.*`
- `README.md` — atualização completa do fluxo

**Arquivos novos:**
- `upload_s3.py` — módulo Python para multipart upload com boto3
- `generate-docs.py` — script de pós-processamento local

**Dependências novas:**
- `boto3` — multipart upload S3
- `pypdf` — leitura de PDF da pauta
- `python-docx` — manipulação de templates `.docx`
- `python-dotenv` — carregamento de `.env`
- `httpx` ou `requests` — chamadas HTTP ao OpenRouter

**Variáveis de ambiente:**
- `OPENROUTER_API_KEY` — obrigatória para `generate-docs.py`

**Sem breaking changes** — o fluxo existente de transcrição via EC2 é preservado; as melhorias são aditivas.
