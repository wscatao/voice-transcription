# 🎙️ Voice Transcription

CLI de transcrição de áudio usando [`faster-whisper`](https://github.com/SYSTRAN/faster-whisper) — processamento local via CPU ou em GPU na AWS para arquivos longos.

---

## ✨ Funcionalidades

- 🎯 Transcrição de alta qualidade com o modelo Whisper (tiny → large-v3)
- 🌍 Detecção automática de idioma ou especificação explícita
- 🔇 Filtro VAD — remove silêncio e ruído de fundo (ideal para reuniões)
- 📊 Barra de progresso com estimativa de tempo restante
- ☁️ Deploy automatizado na AWS com GPU NVIDIA (T4 / A10G)
- 💸 Uso de spot instances para economia de até 70%
- 🔒 Sem SSH — acesso via AWS SSM Session Manager

---

## 🛠️ Formatos Suportados

`mp3` • `mp4` • `wav` • `m4a` • `ogg` • `flac` • `webm` • `mkv`

---

## 🚀 Início Rápido (local)

### Pré-requisitos

- Python 3.11+
- [`uv`](https://github.com/astral-sh/uv)

> **WSL:** o projeto vive em `/mnt/s/` (filesystem Windows, sem suporte a symlinks).
> O `.venv` é armazenado no filesystem Linux em `~/.venvs/voice-transcription`.

```bash
# Setup inicial
uv venv ~/.venvs/voice-transcription --python 3.11
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv sync

# Transcrever um arquivo
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run transcribe.py input/audio.mp3
```

### Opções da CLI

```
uso: transcribe.py <audio_file> [opções]

argumentos:
  audio_file              Caminho para o arquivo de áudio

opções:
  -o, --output PATH       Arquivo ou pasta de saída (padrão: output/<nome>.txt)
  -l, --language LANG     Idioma do áudio, ex: pt, en (padrão: detecção automática)
  -m, --model MODEL       Modelo Whisper: tiny, base, small, medium, large-v3 (padrão: medium)
  --beam-size N           Tamanho do beam search — maior = melhor qualidade (padrão: 10)
  --vad-filter            Ativa filtro de silêncio/ruído (padrão: ativado)
  --no-vad-filter         Desativa o filtro VAD
  --device DEVICE         cpu ou cuda (padrão: cpu)
  --compute-type TYPE     int8, float16, float32 (padrão: int8 para cpu, float16 para cuda)
```

### Exemplos

```bash
# Transcrição básica em português
uv run transcribe.py input/reuniao.m4a --language pt

# Máxima qualidade, saída específica
uv run transcribe.py input/audio.mp3 --model large-v3 --language pt --output output/resultado.txt

# Sem filtro VAD (música, narração contínua)
uv run transcribe.py input/podcast.mp3 --no-vad-filter
```

---

## 🤖 Modelos Disponíveis

| Modelo | VRAM | Velocidade | Qualidade |
|--------|------|------------|-----------|
| `tiny` / `base` | ~1 GB | ⚡⚡⚡ | ⭐⭐ |
| `small` | ~2 GB | ⚡⚡ | ⭐⭐⭐ |
| **`medium`** | ~5 GB | ⚡ | ⭐⭐⭐⭐ — **padrão** |
| `large-v3` | ~10 GB | 🐢 | ⭐⭐⭐⭐⭐ — recomendado para AWS |

---

## ☁️ Deploy na AWS (GPU)

Para áudios longos, use a infraestrutura AWS com GPU NVIDIA para transcrever até **20x mais rápido** que CPU.

### Pré-requisitos AWS

- [Terraform](https://developer.hashicorp.com/terraform/install) >= 1.5
- [AWS CLI](https://aws.amazon.com/cli/) configurado
- [SSM Plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html) instalado
- Cota EC2 para instâncias G aprovada (on-demand e/ou spot)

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

### Uso (automático)

```bash
# Fluxo completo: upload → EC2 GPU → download → destroy
./transcribe-aws.sh input/reuniao.m4a

# Com opções
./transcribe-aws.sh input/audio.mp4 --language en --model large-v3 --no-spot
```

O script cuida de tudo: upload do código e áudio para o S3, provisiona a EC2, aguarda a transcrição terminar, baixa o resultado e destrói a infraestrutura.

### Monitoramento via SSM

```bash
# Conectar na instância sem SSH
aws ssm start-session --target <instance-id> --region us-east-1

# Ver log em tempo real (dentro da sessão — use sudo su - primeiro)
sudo su -
tail -f /var/log/transcription.log
```

### Verificar resultado no S3

```bash
aws s3 ls s3://SEU-BUCKET/output/ --human-readable
aws s3 cp s3://SEU-BUCKET/output/audio.txt output/
```

---

## 💰 Custos AWS Estimados

| Instância | GPU | VRAM | On-demand | Spot (~70% off) |
|-----------|-----|------|-----------|-----------------|
| `g4dn.xlarge` | NVIDIA T4 | 16 GB | ~$0.53/h | ~$0.16/h |
| `g5.xlarge` | NVIDIA A10G | 24 GB | ~$1.01/h | ~$0.30/h |

**Exemplo real:** áudio de 2h com `large-v3` em `g4dn.xlarge` spot → ~5 minutos → **~$0.01**

---

## 🏗️ Arquitetura

```
voice-transcription/
├── transcribe.py            # CLI principal
├── transcribe-aws.sh        # Orquestração do ciclo AWS completo
├── terraform/
│   ├── permanent/           # IAM role, S3 bucket (criado uma vez)
│   └── transient/           # EC2 efêmera (criada e destruída por job)
│       └── user_data.sh.tpl # Script que roda na EC2 ao inicializar
├── input/                   # Áudios para transcrever (não versionado)
└── output/                  # Transcrições geradas (não versionado)
```

### Como funciona o deploy AWS

```
Local                          S3                        EC2 (GPU)
  │                             │                            │
  ├─── upload código ──────────►│                            │
  ├─── upload áudio ───────────►│                            │
  ├─── terraform apply ─────────────────────────────────────►│
  │                             │◄─── download código ───────┤
  │                             │◄─── download áudio ────────┤
  │                             │      transcreve... ────────┤
  │                             │◄─── upload .txt ───────────┤
  │◄─── download .txt ──────────┤      shutdown  ────────────┤
  └─── terraform destroy ───────────────────────────────────►│ (terminated)
```

A EC2 **não tem inbound rules** — sem SSH, sem exposição pública. Acesso somente via SSM.

---

## 🔧 Desenvolvimento

```bash
# Lint
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run ruff check transcribe.py

# Format
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run ruff format transcribe.py

# Adicionar dependência
UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv add <pacote>
```

---

## ⚠️ Nota sobre AMD GPU (local)

O backend CTranslate2 do `faster-whisper` **não suporta ROCm**. A GPU AMD Radeon RX 6650 XT não é utilizada — todo o processamento local roda em CPU com `int8`.

Para uso com GPU, utilize o deploy AWS com instâncias NVIDIA.
