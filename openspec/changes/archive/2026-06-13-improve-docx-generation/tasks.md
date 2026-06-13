## 1. Trocar modelo de geração

- [x] 1.1 Atualizar constante `MODEL` em `generate-docs.py` de `google/gemini-2.0-flash-lite-001` para `anthropic/claude-sonnet-4-6`
- [x] 1.2 Verificar que a constante `OPENROUTER_API_URL` e o formato do payload não precisam de alteração (mesma API OpenRouter)

## 2. Corrigir bug de duplicação em `_add_paragraph`

- [x] 2.1 Implementar função auxiliar `_resolve_style(doc, name)` que retorna o objeto de estilo se existir no documento, ou `None` se não existir (sem lançar exceção)
- [x] 2.2 Reescrever `_add_paragraph` para usar `_resolve_style` em vez de try/except: criar o parágrafo e atribuir o estilo resolvido diretamente, sem bloco de fallback que re-insere
- [x] 2.3 Verificar manualmente com script Python que o template `ata_reuniao.docx` tem `Heading 1`, `Heading 2`, `Heading 3` e `List Paragraph` — confirmar nomes exatos para o mapeamento

## 3. Reescrever `_fill_from_markdown` com suporte completo

- [x] 3.1 Implementar parser linha por linha que suporta: `# / ## / ###` → Heading 1/2/3, `- ` e `* ` → List Paragraph, `1. N. ` (regex) → List Paragraph, linhas vazias → ignoradas
- [x] 3.2 Implementar suporte a negrito inline: separar runs em cada parágrafo dividindo o texto em segmentos `**...**` e atribuindo `run.bold = True` nos segmentos marcados
- [x] 3.3 Remover o bloco try/except em `clone_template_with_content` que fazia fallback para texto puro — a nova implementação não deve precisar de fallback silencioso

## 4. Atualizar prompt para o modelo

- [x] 4.1 Adicionar instrução explícita no prompt da ata e do resumo listando os elementos Markdown suportados: `# ## ###` para seções, `**texto**` para negrito, `- item` para listas, `1. item` para listas numeradas — sem usar tabelas, HTML ou outros elementos

## 5. Verificação

- [x] 5.1 Rodar script de inspeção Python no output gerado e confirmar: zero parágrafos duplicados, estilos aplicados corretamente, header com 1 drawing preservado
- [x] 5.2 Abrir o `.docx` gerado no LibreOffice ou Word e confirmar visualmente: timbrado no lugar correto, formatação de seções visível, sem texto repetido
