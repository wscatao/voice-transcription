# Voice Transcription — Infraestrutura AWS

Infraestrutura Terraform para rodar transcrições com `faster-whisper` em GPU na AWS de forma efêmera (paga apenas pelo tempo de uso).

## Estrutura

```
terraform/
├── permanent/          # Criado uma vez, nunca destruído
│   ├── main.tf         # S3 bucket + IAM role/instance profile
│   ├── variables.tf
│   └── outputs.tf
└── transient/          # Criado e destruído a cada transcrição
    ├── main.tf         # EC2 g4dn.xlarge + Security Group
    ├── variables.tf
    ├── outputs.tf
    └── terraform.tfvars.example

transcribe-aws.sh       # Script que orquestra o ciclo completo
```

## Pré-requisitos

- [Terraform](https://developer.hashicorp.com/terraform/install) >= 1.5
- [AWS CLI](https://aws.amazon.com/cli/) configurado (`aws configure`)
- Permissões IAM: EC2, S3, IAM

## Setup inicial (uma vez)

### 1. Criar infraestrutura permanente

```bash
cd terraform/permanent

# Edite terraform.tfvars com um nome único para o bucket
cat > terraform.tfvars <<EOF
aws_region  = "us-east-1"
bucket_name = "voice-transcription-seunome-2024"
EOF

terraform init
terraform apply
```

Anote os outputs — você vai precisar deles:
```
bucket_name           = "voice-transcription-seunome-2024"
instance_profile_name = "voice-transcription-instance-profile"
```

### 2. Configure o script de orquestração

Edite `transcribe-aws.sh` e defina `BUCKET_NAME` com o valor acima.

## Uso

### Modo simples (script tudo-em-um)

```bash
chmod +x transcribe-aws.sh

# Transcrição com configurações padrão (pt, large-v3, spot)
./transcribe-aws.sh input/reuniao.mp3

# Com opções
./transcribe-aws.sh input/audio.mp4 --language en --model medium

# Sem spot instance (mais caro, mas sem risco de interrupção)
./transcribe-aws.sh input/audio.mp3 --no-spot
```

O script vai:
1. Fazer upload do código + áudio para o S3
2. Subir a EC2 via `terraform apply`
3. Aguardar a transcrição terminar (a EC2 se auto-desliga)
4. Baixar o `.txt` do S3 para `output/`
5. Destruir a infraestrutura via `terraform destroy`

### Modo manual (controle total)

```bash
# 1. Upload do áudio
aws s3 cp input/reuniao.mp3 s3://SEU-BUCKET/input/reuniao.mp3

# 2. Subir infraestrutura
cd terraform/transient
cp terraform.tfvars.example terraform.tfvars
# edite terraform.tfvars com seu bucket, arquivo e parâmetros
terraform init
terraform apply

# 3. Acompanhar progresso (opcional)
INSTANCE_ID=$(terraform output -raw instance_id)
aws ssm start-session --target $INSTANCE_ID
# dentro da sessão: tail -f /var/log/transcription.log

# 4. Aguardar a instância terminar e baixar resultado
aws s3 cp s3://SEU-BUCKET/output/ output/ --recursive

# 5. Destruir infraestrutura
terraform destroy
```

## Custos estimados

| Instância | GPU | VRAM | On-demand | Spot (~70% off) |
|-----------|-----|------|-----------|-----------------|
| g4dn.xlarge | NVIDIA T4 | 16 GB | ~$0.53/h | ~$0.16/h |
| g5.xlarge | NVIDIA A10G | 24 GB | ~$1.01/h | ~$0.30/h |

**Exemplo:** Áudio de 2 horas com `large-v3` em `g4dn.xlarge` spot:
- Tempo de processamento: ~5–10 minutos
- Custo: ~$0.01–0.03

## Monitoramento

### Ver log de transcrição em tempo real (SSM — sem SSH)
```bash
aws ssm start-session --target <instance-id>
# dentro: tail -f /var/log/transcription.log
```

### Ver estado da instância
```bash
aws ec2 describe-instances \
  --filters "Name=tag:Project,Values=voice-transcription" \
  --query "Reservations[].Instances[].[InstanceId,State.Name,LaunchTime]" \
  --output table
```

### Listar transcrições no S3
```bash
aws s3 ls s3://SEU-BUCKET/output/
```

## Decisões de arquitetura

**Por que User Data em vez de SSH?**
O script de transcrição é executado automaticamente na inicialização da EC2 via User Data. A instância não precisa de acesso externo — ela baixa os arquivos do S3, processa e faz upload do resultado, depois se auto-termina. Isso elimina a necessidade de key pairs, simplifica a segurança (sem inbound rules) e automatiza o ciclo completo.

**Por que dois módulos Terraform (permanent/transient)?**
O bucket S3 e as roles IAM são recursos que devem persistir entre execuções. Separá-los evita o risco de acidentalmente destruir dados ao rodar `terraform destroy` no módulo transient.

**Por que spot instances?**
Para transcrições de áudio (~5–60 minutos), o risco de interrupção de spot é aceitável e a economia é de ~70%. Se o job for interrompido, basta rodar novamente.
