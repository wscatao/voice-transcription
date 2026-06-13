## 1. Preparação do Projeto

- [x] 1.1 Adicionar `.env` e `.env.*` ao `.gitignore`
- [x] 1.2 Adicionar dependências ao `pyproject.toml`: `boto3`, `pypdf`, `python-docx`, `python-dotenv`, `httpx`
- [x] 1.3 Sincronizar o venv: `UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv sync`

## 2. Módulo de Upload Multipart (upload_s3.py)

- [x] 2.1 Criar `upload_s3.py` com função `upload_file(file_path, bucket, key)` usando `boto3.s3.transfer` com `TransferConfig`
- [x] 2.2 Implementar callback de progresso com `tqdm` mostrando bytes enviados, porcentagem e velocidade (MB/s)
- [x] 2.3 Adicionar CLI (`argparse`) para chamada direta: `upload_s3.py --file <path> --bucket <bucket> --key <key>`
- [x] 2.4 Implementar normalização de `--description`: lowercase, espaços e caracteres especiais → hífens, hífens duplicados removidos
- [x] 2.5 Testar upload de arquivo grande localmente (ex: `input/ordem_dia_reuniao.pdf` como smoke test)

## 3. Convenção de Nomenclatura

- [x] 3.1 Criar função utilitária `make_filename(description, date, tipo, ext)` que retorna `YYYYMMDD-<description>-<tipo>.<ext>`
- [x] 3.2 Usar a função em `upload_s3.py` para construir a chave S3 do áudio
- [x] 3.3 Garantir que o mesmo prefixo `YYYYMMDD-<description>` seja passado via variável de ambiente ou argumento para o `user_data.sh.tpl` (para nomear a transcrição na EC2)

## 4. Progresso da EC2 (user_data.sh.tpl)

- [x] 4.1 Adicionar escrita do status inicial `{"phase": "starting"}` no S3 antes do início da transcrição
- [x] 4.2 Implementar background job em bash que a cada 30s: obtém duração total do áudio via `ffprobe`, conta segmentos processados no log, calcula `progress_pct` e `eta_sec`, e escreve JSON no S3
- [x] 4.3 Adicionar escrita do status final `{"phase": "done", "progress_pct": 100}` após a transcrição concluir
- [x] 4.4 Passar `DATE_PREFIX` e `DESCRIPTION` como variáveis Terraform para o `user_data.sh.tpl` para nomear o arquivo de status e a transcrição corretamente
- [x] 4.5 Atualizar `terraform/transient/main.tf` e `variables.tf` com as novas variáveis

## 5. Polling de Status no transcribe-aws.sh

- [x] 5.1 Adicionar argumento `--description` como obrigatório em `transcribe-aws.sh`, encerrar com exit 1 se ausente
- [x] 5.2 Substituir `aws s3 cp <audio>` por chamada a `uv run upload_s3.py --file ... --bucket ... --key ...`
- [x] 5.3 Implementar loop de polling: a cada 30s faz `aws s3 cp s3://<bucket>/status/<prefix>.json /tmp/status.json`, lê os campos e exibe progresso no terminal
- [x] 5.4 Encerrar polling quando `phase == "done"` ou quando a instância EC2 entrar em `terminated`
- [x] 5.5 Atualizar download da transcrição para usar a nomenclatura `YYYYMMDD-<description>-transcricao.txt`
- [x] 5.6 Remover arquivo de status do S3 após download bem-sucedido (`aws s3 rm s3://<bucket>/status/<prefix>.json`)

## 6. Script de Geração de Documentos (generate-docs.py)

- [x] 6.1 Criar `generate-docs.py` com `argparse`: `--transcript`, `--agenda`, `--template-ata`, `--template-resumo`, `--description`
- [x] 6.2 Implementar carregamento de `OPENROUTER_API_KEY` via `os.environ` com fallback para `.env` usando `python-dotenv`; encerrar com erro claro se ausente
- [x] 6.3 Implementar extração de texto do PDF de agenda via `pypdf`
- [x] 6.4 Implementar extração de texto dos templates `.docx` via `python-docx` (para uso como few-shot no prompt)
- [x] 6.5 Implementar função `call_openrouter(system, messages, model)` via `httpx` com tratamento de erros HTTP
- [x] 6.6 Montar prompt da ata: system (secretário formal), contexto (agenda PDF), exemplo (template ata), conteúdo (transcrição), instrução (gerar no mesmo estilo)
- [x] 6.7 Montar prompt do resumo: system (analista executivo), contexto (agenda PDF), exemplo (template resumo), conteúdo (transcrição), instrução (gerar resumo executivo)
- [x] 6.8 Implementar `clone_template_with_content(template_path, markdown_content, output_path)`: abre template, limpa body, mapeia Markdown → estilos Word, preserva header
- [x] 6.9 Implementar fallback de texto puro caso o parser Markdown falhe, com log de aviso via `structlog`
- [x] 6.10 Salvar outputs com nomenclatura `YYYYMMDD-<description>-ata.docx` e `YYYYMMDD-<description>-resumo.docx` em `output/`
- [x] 6.11 Exibir caminhos completos dos arquivos gerados ao final

## 7. Atualização do README

- [x] 7.1 Atualizar seção de fluxo AWS com: `--description`, multipart upload, progress bar, nomenclatura de arquivos
- [x] 7.2 Documentar `generate-docs.py`: argumentos, variável `OPENROUTER_API_KEY`, como criar o `.env`
- [x] 7.3 Documentar estrutura de `templates/` e como substituir os templates
- [x] 7.4 Atualizar seção de dependências com os novos pacotes
- [x] 7.5 Atualizar exemplos de uso com o fluxo completo (Fase 1 → Fase 2)
