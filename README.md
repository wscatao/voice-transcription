# Voice Transcription + Document Generation

CLI de transcrição de áudio usando [`faster-whisper`](https://github.com/SYSTRAN/faster-whisper) e geração automática de atas e resumos via OpenRouter — processamento local via CPU ou em GPU na AWS para arquivos longos.

---

## Funcionalidades

- Transcrição de alta qualidade com o modelo Whisper (tiny → large-v3)
- Detecção automática de idioma ou especificação explícita
- Filtro VAD — remove silêncio e ruído de fundo (ideal para reuniões)
- Barra de progresso com estimativa de tempo restante
- Deploy automatizado na AWS com GPU NVIDIA (T4 / A10G)
- Upload multipart com progress bar para arquivos grandes
- Visibilidade do progresso da EC2 em tempo real (sem SSM)
- Nomenclatura padronizada `YYYYMMDD-<descrição>` em todos os arquivos
- Geração de ata e resumo `.docx` via IA (OpenRouter)
- Instâncias on-demand dedicadas (spot não suportado com auto-shutdown)
- Sem SSH — acesso via AWS SSM Session Manager

---

## Formatos Suportados

`mp3` • `mp4` • `wav` • `m4a` • `ogg` • `flac` • `webm` • `mkv`

---

## Fluxo Completo

```
Fase 1 — Transcrição na AWS
────────────────────────────────────────────────────────────────
./transcribe-aws.sh input/audio.m4a --description "assembleia-maio"

  Local (multipart upload + progress bar)
    → S3: input/20260514-assembleia-maio.m4a

  EC2 g4dn.xlarge (GPU T4)
    → faster-whisper large-v3
    → escreve progresso em S3 a cada 30s (você acompanha no terminal)
    → S3: output/20260514-assembleia-maio-transcricao.txt

  Download local
    → output/20260514-assembleia-maio-transcricao.txt

Fase 2 — Geração de Documentos (local)
────────────────────────────────────────────────────────────────
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run generate-docs.py \
  --transcript output/20260514-assembleia-maio-transcricao.txt \
  --agenda input/ordem_dia_reuniao.pdf \
  --template-ata input/ata_reuniao.docx \
  --template-resumo input/resumo_reuniao.docx \
  --description "assembleia-maio"

  OpenRouter (google/gemini-2.0-flash-lite-001)
    → output/20260514-assembleia-maio-ata.docx
    → output/20260514-assembleia-maio-resumo.docx
```

---

## Início Rápido (local)

### Pré-requisitos

- Python 3.11+
- [`uv`](https://github.com/astral-sh/uv)

> **WSL:** o projeto vive em `/mnt/s/` (filesystem Windows, sem suporte a symlinks).
> O `.venv` é armazenado no filesystem Linux em `~/.venvs/voice-transcription`.

```bash
# Setup inicial
uv venv ~/.venvs/voice-transcription --python 3.11
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv sync

# Transcrever um arquivo localmente
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run transcribe.py input/audio.mp3
```

### Opções da CLI de transcrição

```
uso: transcribe.py <audio_file> [opções]

  audio_file              Caminho para o arquivo de áudio
  -o, --output PATH       Arquivo ou pasta de saída (padrão: output/<nome>.txt)
  -l, --language LANG     Idioma do áudio, ex: pt, en (padrão: detecção automática)
  -m, --model MODEL       Modelo Whisper: tiny, base, small, medium, large-v3 (padrão: medium)
  --beam-size N           Tamanho do beam search (padrão: 10)
  --device DEVICE         cpu ou cuda (padrão: cpu)
  --compute-type TYPE     int8, float16, float32
```

---

## Deploy na AWS (GPU)

Para áudios longos, use a infraestrutura AWS com GPU NVIDIA para transcrever até **20x mais rápido** que CPU.

### Pré-requisitos AWS

- [Terraform](https://developer.hashicorp.com/terraform/install) >= 1.5
- [AWS CLI](https://aws.amazon.com/cli/) configurado
- [SSM Plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html) instalado
- Cota EC2 on-demand para instâncias G aprovada (`Running On-Demand G instances`)

### Setup inicial (uma vez)

```bash
cd terraform/permanent

cat > terraform.tfvars <<EOF
aws_region  = "us-east-1"
bucket_name = "voice-transcription-seunome-2026"
EOF

terraform init && terraform apply
```

Configure o bucket em `transcribe-aws.sh`:
```bash
BUCKET_NAME="voice-transcription-seunome-2026"
```

### Uso

```bash
# Fluxo completo: upload multipart → EC2 GPU → progress em tempo real → download → destroy
./transcribe-aws.sh input/reuniao.m4a --description "assembleia-alexandria-maio"

# Com opções
./transcribe-aws.sh input/audio.mp4 \
  --description "reuniao-produto-sprint-42" \
  --language pt \
  --model large-v3
```

O argumento `--description` é obrigatório. Ele define o prefixo de todos os arquivos gerados.

### Progresso em tempo real

Enquanto a EC2 transcreve, o terminal exibe o progresso sem precisar de SSM:

```
▶ [4/4] Aguardando conclusão da transcrição...

  [20:15:33] 74% · ETA 00:02:10 · 19.3x real-time
  └─ [1:24:17 → 1:24:22] "...o balancete do exercício..."
  [20:16:03] 82% · ETA 00:01:40 · 19.8x real-time
  └─ [1:33:05 → 1:33:11] "...a proposta foi aprovada..."
```

### Nomenclatura dos arquivos

Todos os arquivos seguem o padrão `YYYYMMDD-<description>-<tipo>.<ext>`:

| Arquivo | Exemplo |
|---|---|
| Áudio no S3 | `input/20260514-assembleia-alexandria.m4a` |
| Transcrição | `output/20260514-assembleia-alexandria-transcricao.txt` |
| Ata gerada | `output/20260514-assembleia-alexandria-ata.docx` |
| Resumo gerado | `output/20260514-assembleia-alexandria-resumo.docx` |

---

## Geração de Documentos

Após a transcrição, gere ata e resumo formatados automaticamente via IA.

### Configuração da API Key

Crie um arquivo `.env` na raiz do projeto (nunca sobe para o git):

```bash
OPENROUTER_API_KEY=sk-or-...
```

Ou exporte a variável de ambiente antes de executar:

```bash
export OPENROUTER_API_KEY=sk-or-...
```

### Templates

Coloque os templates `.docx` (com papel timbrado) em `input/`:

```
input/
├── ata_reuniao.docx        # Template de ata — usado como referência de estilo
├── resumo_reuniao.docx     # Template de resumo executivo
└── ordem_dia_reuniao.pdf   # Pauta/edital da reunião (fornecido por reunião)
```

Os templates são exemplos de documentos reais — a IA aprende o estilo e reproduz para a nova reunião.

### Uso

```bash
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run generate-docs.py \
  --transcript output/20260514-assembleia-alexandria-transcricao.txt \
  --agenda input/ordem_dia_reuniao.pdf \
  --template-ata input/ata_reuniao.docx \
  --template-resumo input/resumo_reuniao.docx \
  --description "assembleia-alexandria-maio"
```

### Opções

```
  --transcript PATH       Arquivo .txt com a transcrição (obrigatório)
  --agenda PATH           PDF com a ordem do dia / pauta (obrigatório)
  --template-ata PATH     Template .docx de ata (obrigatório)
  --template-resumo PATH  Template .docx de resumo (obrigatório)
  --description TEXT      Descrição para nomenclatura dos arquivos (obrigatório)
```

### Modelo

`google/gemini-2.0-flash-lite-001` via OpenRouter — contexto de 1M tokens (suporta transcrições de qualquer duração), custo ~$0,01 por execução completa.

---

## Custos AWS Estimados

| Instância | GPU | VRAM | On-demand |
|-----------|-----|------|-----------|
| `g4dn.xlarge` | NVIDIA T4 | 16 GB | ~$0.53/h |
| `g5.xlarge` | NVIDIA A10G | 24 GB | ~$1.01/h |

> Spot instances não são suportadas: o `shutdown -h now` dentro do `user_data` não aciona o `terminate` em spot, impedindo o auto-shutdown e o `terraform destroy`.

**Exemplo real:** áudio de 2h com `large-v3` em `g4dn.xlarge` on-demand → ~5 minutos → **~$0.04**

---

## Arquitetura

```
voice-transcription/
├── transcribe.py            # CLI de transcrição (roda localmente ou na EC2)
├── transcribe-aws.sh        # Orquestra Fase 1: upload → EC2 → download
├── upload_s3.py             # Multipart upload com progress bar (boto3)
├── generate-docs.py         # Fase 2: transcrição → ata + resumo .docx
├── terraform/
│   ├── permanent/           # IAM role, S3 bucket (criado uma vez)
│   └── transient/           # EC2 efêmera (criada e destruída por job)
│       └── user_data.sh.tpl # Script que roda na EC2 ao inicializar
├── input/                   # Áudios, templates e pautas (não versionado)
└── output/                  # Transcrições e documentos gerados (não versionado)
```

### Como funciona o deploy AWS

```
Local                          S3                        EC2 (GPU)
  │                             │                            │
  ├─── upload código ──────────►│                            │
  ├─── upload áudio (mp) ──────►│ input/YYYYMMDD-desc.m4a   │
  ├─── terraform apply ─────────────────────────────────────►│
  │                             │◄─── download código ───────┤
  │                             │◄─── download áudio ────────┤
  │                             │      transcreve...          │
  │◄─── status JSON (30s) ──────│◄─── escreve progresso ─────┤
  │                             │◄─── upload .txt ───────────┤
  │◄─── download .txt ──────────│ output/YYYYMMDD-desc.txt   │
  └─── terraform destroy ────────────────────────────────────►│ (terminated)
```

A EC2 **não tem inbound rules** — sem SSH, sem exposição pública. Acesso somente via SSM (emergência).

---

## Desenvolvimento

```bash
# Lint
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run ruff check transcribe.py generate-docs.py upload_s3.py

# Format
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run ruff format transcribe.py generate-docs.py upload_s3.py

# Adicionar dependência
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv add <pacote>
```

---

## Nota sobre AMD GPU (local)

O backend CTranslate2 do `faster-whisper` **não suporta ROCm**. A GPU AMD Radeon RX 6650 XT não é utilizada — todo o processamento local roda em CPU com `int8`.

Para uso com GPU, utilize o deploy AWS com instâncias NVIDIA.
