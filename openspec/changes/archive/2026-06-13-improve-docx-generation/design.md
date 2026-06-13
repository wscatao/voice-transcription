## Context

`generate-docs.py` gera atas e resumos `.docx` a partir de transcrições de reunião. O pipeline atual:

1. Abre o template `.docx`
2. Limpa o body (mantendo `sectPr` com referência ao header/timbrado)
3. Chama OpenRouter com `google/gemini-2.0-flash-lite-001` para gerar Markdown
4. Converte Markdown → parágrafos Word linha por linha via `_fill_from_markdown`

Dois bugs foram confirmados inspecionando `output/20260515-assembleia-alexandria-maio-ata.docx`:
- Cada parágrafo aparece exatamente 2× (72 parágrafos para ~36 linhas de conteúdo)
- Todos os estilos aparecem como `'?'` — nenhum estilo foi aplicado corretamente

A causa raiz da duplicação: `_add_paragraph` usa try/except onde o `except` re-insere o parágrafo que o bloco `try` já inseriu no XML antes de lançar a exceção de estilo.

## Goals / Non-Goals

**Goals:**
- Eliminar a duplicação de parágrafos no output `.docx`
- Aplicar corretamente estilos do template (`Heading 1`, `List Paragraph`, estilo padrão)
- Suportar negrito, listas numeradas e tabelas simples no output
- Melhorar a qualidade do conteúdo gerado trocando para `anthropic/claude-sonnet-4-6`

**Non-Goals:**
- Suportar formatação complexa (colunas, caixas de texto, SmartArt)
- Mudar a estrutura dos prompts ou o fluxo de chamada à API
- Trocar a biblioteca `python-docx` por outra solução de geração de Word

## Decisions

### Decisão 1 — Corrigir `_add_paragraph` sem try/except

**Escolhido:** Verificar se o estilo existe no documento antes de aplicá-lo. Se não existir, usar o estilo padrão (`None`).

```python
def _get_style(doc, name):
    try:
        return doc.styles[name]
    except KeyError:
        return None  # usa estilo padrão do Word
```

**Alternativa descartada:** Remover o try/except e deixar falhar — quebraria em templates que não têm os estilos usados pelo código.

**Por quê:** Solução defensiva que nunca duplica parágrafos e degrada graciosamente quando o estilo não existe.

---

### Decisão 2 — Renderização de Markdown via parsing com `python-docx` nativo

**Escolhido:** Implementar parser Markdown → python-docx sem dependências externas, cobrindo os elementos usados pelo modelo:
- `# / ## / ###` → `Heading 1 / 2 / 3` (com fallback para estilo padrão se não existir)
- `**texto**` → `run` com `bold=True`
- `- item` → `List Paragraph` style
- `1. item` → `List Paragraph` style (numeração manual no texto enquanto não há estilo de lista numerada)
- Linhas vazias → ignoradas (sem parágrafo em branco desnecessário)
- Texto normal → parágrafo com estilo padrão

**Alternativa descartada:** `markdown2` + `htmldocx` — adiciona duas dependências externas para um conjunto limitado de elementos. O subset necessário é pequeno o suficiente para implementar diretamente.

**Alternativa descartada:** Pedir ao modelo para gerar XML Word diretamente — frágil, difícil de validar, modelo pode gerar XML inválido.

---

### Decisão 3 — Modelo: `anthropic/claude-sonnet-4-6` via OpenRouter

**Escolhido:** Trocar `MODEL` de `google/gemini-2.0-flash-lite-001` para `anthropic/claude-sonnet-4-6`.

- Mesma API OpenRouter, sem mudança na lógica de chamada
- Contexto de 200k tokens — suficiente para qualquer transcrição realista (~2h de reunião ≈ 50k tokens)
- Custo estimado: ~$0.30–0.60 por execução completa (vs ~$0.01 atual) — aceitável dado o uso ocasional

**Alternativa considerada:** `google/gemini-2.5-pro` — contexto de 1M tokens, custo similar, mas Claude gera documentos formais em português com mais fidelidade ao estilo do template.

**Alternativa considerada:** API Anthropic diretamente (sem OpenRouter) — mesma qualidade, menor custo por token, mas exigiria segunda chave de API e segunda dependência (`anthropic` SDK).

## Risks / Trade-offs

- **Custo maior por execução** → Uso é ocasional (por reunião), ~$0.50 é aceitável. Documentar no README.
- **Contexto limitado a 200k tokens** → Transcrições de reuniões longas (~3–4h) podem se aproximar do limite. Mitigação: o modelo receberá aviso se o input ultrapassar 150k tokens.
- **Parser Markdown próprio não cobre 100% do Markdown** → O modelo será instruído explicitamente no prompt a usar apenas os elementos suportados (`#`, `##`, `###`, `**`, `-`, `1.`). Elementos não suportados serão renderizados como texto plano.

## Migration Plan

1. Atualizar `MODEL` em `generate-docs.py`
2. Corrigir `_add_paragraph` e `_fill_from_markdown`
3. Testar com o mesmo template e transcrição usados anteriormente
4. Verificar output com inspeção Python (zero parágrafos duplicados, estilos corretos)
5. Não há migração de dados — outputs anteriores permanecem; novos outputs substituem.
