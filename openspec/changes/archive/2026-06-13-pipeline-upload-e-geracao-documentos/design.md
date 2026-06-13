## Context

O projeto é um CLI de transcrição de áudio que orquestra uma instância EC2 spot (g4dn.xlarge, GPU T4) na AWS para rodar `faster-whisper`. O fluxo atual usa `aws s3 cp` para upload, não tem nomenclatura consistente, e não oferece visibilidade do progresso da EC2 sem conexão SSM. A saída é um `.txt` bruto.

O ambiente de desenvolvimento roda em WSL2 sobre Windows filesystem (`/mnt/s/`). O `.venv` fica em `~/.venvs/voice-transcription` (Linux filesystem) por limitação de symlinks. Todos os scripts novos devem seguir o padrão `UV_PROJECT_ENVIRONMENT=~/.venvs/voice-transcription uv run`.

## Goals / Non-Goals

**Goals:**
- Upload de áudio com multipart real, progress bar e retry por parte
- Nomenclatura `YYYYMMDD-<description>-<tipo>.<ext>` em todos os arquivos S3 e locais
- Progresso da transcrição EC2 visível localmente sem SSM (polling S3)
- Script local `generate-docs.py` que produz ata e resumo `.docx` via OpenRouter
- Proteção da API key via variável de ambiente (`.env` não entra no git)

**Non-Goals:**
- Mover o pós-processamento para a EC2 (Fase 2 futura)
- Suporte a outros modelos de LLM além do OpenRouter
- Interface web ou API REST
- Suporte a múltiplos idiomas no `generate-docs.py` (foco em PT-BR)

## Decisions

### D1 — Multipart upload: boto3 em módulo separado, não boto3 inline no bash

**Decisão:** criar `upload_s3.py` como módulo Python standalone, chamado pelo `transcribe-aws.sh` via `uv run`.

**Alternativas consideradas:**
- `aws s3 cp --multipart-chunksize` — faz multipart mas sem progress bar real nem controle de threads
- boto3 inline no bash via `python3 -c "..."` — ilegível e difícil de manter

**Rationale:** o projeto já usa Python como linguagem principal. Um módulo separado é testável, tem progress bar via `tqdm`, e é reutilizável para outros uploads futuros (templates, pauta).

---

### D2 — Progresso da EC2: JSON de status no S3, não CloudWatch nem SSM

**Decisão:** o `user_data.sh.tpl` escreve `status/<YYYYMMDD-description>.json` no S3 a cada 30 s. O `transcribe-aws.sh` faz polling com `aws s3 cp` e exibe o status localmente.

**Estrutura do JSON:**
```json
{
  "phase": "transcribing",
  "progress_pct": 74,
  "elapsed_sec": 222,
  "eta_sec": 78,
  "last_segment": "[1:24:17 → 1:24:22] texto...",
  "speed_factor": 19.3
}
```

**Alternativas consideradas:**
- CloudWatch Logs — requer configuração de agent na AMI, permissões extras, mais custo
- SNS notification — só notifica ao final, sem granularidade de progresso
- SSM Run Command output — polling complexo, requer plugin instalado localmente

**Rationale:** S3 é o único serviço já disponível sem configuração extra. A instância já tem permissão de escrita no bucket. O polling local é simples e funciona em qualquer terminal.

**Como o `user_data.sh.tpl` escreve o status:** `transcribe.py` já escreve os segmentos em stdout. O `user_data` redireciona stdout para um log, portanto o status precisa ser calculado com base no tempo decorrido e na duração do áudio (obtida via `ffprobe` antes da transcrição). A cada 30 s um background job lê o log, conta segmentos processados e escreve o JSON no S3.

---

### D3 — Geração de documentos: dois scripts separados ou um unificado?

**Decisão:** `generate-docs.py` é um script independente de `transcribe-aws.sh`. O usuário roda manualmente após o download da transcrição.

**Alternativas consideradas:**
- Integrar como flag `--generate-docs` no `transcribe-aws.sh` — mais conveniente mas acopla lógica de infraestrutura AWS com pós-processamento local
- Script único com subcomandos (`transcribe`, `generate`) — over-engineering para a fase atual

**Rationale:** a separação permite iterar no `generate-docs.py` sem subir EC2. A API key do OpenRouter não precisa estar disponível durante o transcribe. Reduz o blast radius de bugs.

---

### D4 — Geração do .docx: clone de template + preenchimento, não geração do zero

**Decisão:** abrir o template `.docx` com `python-docx`, preservar o header (papel timbrado/logo), limpar o body, e preencher com o conteúdo gerado pela IA.

**Alternativas consideradas:**
- Gerar `.docx` do zero — perde o papel timbrado e os estilos customizados
- Pedir que a IA gere HTML e converter — cadeia frágil, perde formatação
- Usar o template como referência only-text e criar novo arquivo — perde header com logo

**Rationale:** os templates `ata_reuniao.docx` e `resumo_reuniao.docx` já têm o papel timbrado ADCOND embutido no header do Word. Clonar o documento e substituir apenas o body é a abordagem mais simples e fiel ao design desejado.

**Limitação conhecida:** a IA retorna texto, não XML Word. O `generate-docs.py` é responsável por parsear a resposta da IA (esperada em Markdown estruturado) e mapear para parágrafos/estilos do `python-docx`. Formatação muito complexa (tabelas, listas aninhadas) pode precisar de ajuste manual.

---

### D5 — Prompt strategy para o OpenRouter

**Decisão:** 2 chamadas separadas (uma para ata, uma para resumo), cada uma com o texto completo do template como exemplo few-shot.

**Estrutura de cada chamada:**
```
system:  papel do assistente (secretário formal de condomínio)
user:    [contexto] texto extraído da agenda PDF
         [exemplo]  texto extraído do template .docx de referência
         [conteúdo] transcrição completa
         [instrução] gerar o documento no mesmo estilo do exemplo
```

**Modelo:** `google/gemini-2.0-flash-lite-001` — contexto de 1M tokens (suporta transcrições longas), custo ~$0,01/execução completa, bom PT-BR.

**Alternativas consideradas:**
- Uma única chamada para os dois documentos — respostas mais longas aumentam risco de truncamento e reduzem qualidade
- Prompt sem exemplo few-shot — qualidade inferior, a IA não conhece o estilo ADCOND

---

### D6 — Nomenclatura de arquivos

**Padrão:** `YYYYMMDD-<description>-<tipo>.<ext>`

| Arquivo | Exemplo |
|---|---|
| Áudio no S3 | `input/20260514-assembleia-alexandria.m4a` |
| Status EC2 | `status/20260514-assembleia-alexandria.json` |
| Transcrição S3 | `output/20260514-assembleia-alexandria-transcricao.txt` |
| Transcrição local | `output/20260514-assembleia-alexandria-transcricao.txt` |
| Ata gerada | `output/20260514-assembleia-alexandria-ata.docx` |
| Resumo gerado | `output/20260514-assembleia-alexandria-resumo.docx` |

O `--description` é normalizado: lowercase, espaços → hífens, caracteres especiais removidos.

## Risks / Trade-offs

**[Risco] Transcrição muito longa excede contexto do modelo**
→ Gemini Flash Lite tem 1M tokens de contexto. Uma reunião de 3h em PT-BR gera ~60k tokens de transcrição — bem dentro do limite. Para casos extremos, implementar chunking (Fase 2).

**[Risco] Resposta da IA em formato inesperado quebra o parser do python-docx**
→ Usar prompt que exige Markdown estruturado com headers `##` para seções. O parser mapeia `##` → `Heading 2`, `###` → `Heading 3`, parágrafos normais → `Normal`. Fallback: escrever tudo como texto puro se o parsing falhar, com log de aviso.

**[Risco] Status JSON não é escrito se a EC2 terminar antes do primeiro ciclo de 30s**
→ O `user_data` escreve um status inicial `{"phase": "starting"}` imediatamente ao iniciar, e `{"phase": "done"}` ao final. O polling local trata ausência do arquivo como "aguardando início".

**[Risco] `ffprobe` não disponível na AMI para calcular duração do áudio**
→ `ffprobe` faz parte do pacote `ffmpeg` que já é instalado pelo `user_data` como dependência do `faster-whisper`. Se falhar, o status omite `progress_pct` e `eta_sec` e exibe apenas o último segmento.

**[Risco] API key do OpenRouter exposta em logs ou processo**
→ A key é lida apenas via `os.environ` ou `.env`. Nunca é logada. O `.env` é adicionado ao `.gitignore`.

## Migration Plan

1. Nenhuma mudança na infraestrutura Terraform (permanent ou transient)
2. `transcribe-aws.sh` é substituído in-place (compatibilidade de argumentos mantida, `--description` é novo)
3. `generate-docs.py` é novo — sem impacto em nada existente
4. Usuário cria `.env` com `OPENROUTER_API_KEY=sk-or-...` antes de usar o `generate-docs.py`

## Open Questions

- ~~Os templates `.docx` devem ser versionados no git?~~ **Decidido:** templates permanecem em `input/` (ignorado pelo git) por enquanto — os arquivos existentes contêm dados sensíveis que precisam de revisão antes de serem versionados. Mover para `templates/` versionado é trabalho futuro.
- O campo `--description` deve ser obrigatório ou opcional (com fallback para o nome do arquivo de áudio)? **Decidido:** obrigatório — força nomenclatura explícita e evita nomes gerados automaticamente que dificultam o gerenciamento manual dos arquivos.
