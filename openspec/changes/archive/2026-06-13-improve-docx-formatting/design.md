## Context

O template `ata_reuniao.docx` usa formatação direta em cada parágrafo — não usa estilos nomeados como "Heading 1". A inspeção do XML revelou:

| Perfil   | Font  | Size  | Bold | Align   | Color   | Before | After |
|----------|-------|-------|------|---------|---------|--------|-------|
| TÍTULO   | Arial | 13pt  | sim  | CENTER  | —       | 16pt   | 3pt   |
| SUBTÍTULO| Arial | 11pt  | sim  | CENTER  | —       | —      | 3pt   |
| ENDEREÇO | Arial | 10pt  | não  | CENTER  | #555555 | —      | 16pt  |
| SEÇÃO    | Arial | 11pt  | sim  | —       | —       | 14pt   | 7pt   |
| CORPO    | Arial | 11pt  | não  | JUSTIFY | —       | 5pt    | 5pt   |
| LISTA    | Arial | 11pt  | não  | JUSTIFY | #333333 | 4pt    | 4pt   |

O script atual usa `doc.styles["Heading 1"]` que aplica o estilo padrão do Word: azul, tamanho diferente, sem espaçamento correto.

## Goals / Non-Goals

**Goals:**
- Reproduzir fielmente a formatação do template: fonte, tamanho, cor, espaçamento, alinhamento
- Gerar bloco de assinaturas ao final da ata
- Manter suporte a negrito inline (`**texto**`)

**Non-Goals:**
- Suportar múltiplos templates com formatações diferentes (hardcoded no template atual)
- Converter tabelas Markdown em tabelas Word
- Suportar imagens inline no conteúdo gerado

## Decisions

### Decisão 1 — Perfis por cópia de XML (deepcopy de pPr + rPr)

**Escolhido:** Ler os parágrafos-modelo do template por índice e copiar seus elementos XML `w:pPr` e `w:rPr` para cada novo parágrafo gerado.

```python
import copy
from lxml import etree

def _copy_para_format(src_para, dst_para):
    """Copy pPr from src paragraph to dst paragraph."""
    src_pPr = src_para._p.find(qn("w:pPr"))
    if src_pPr is not None:
        dst_pPr = copy.deepcopy(src_pPr)
        dst_para._p.insert(0, dst_pPr)

def _copy_run_format(src_run, dst_run):
    """Copy rPr from src run to dst run."""
    src_rPr = src_run._r.find(qn("w:rPr"))
    if src_rPr is not None:
        dst_rPr = copy.deepcopy(src_rPr)
        dst_run._r.insert(0, dst_rPr)
```

**Perfis por índice de parágrafo no template** (identificados na inspeção):
- índice 0 → TÍTULO (Arial 13pt bold center)
- índice 1 → SUBTÍTULO (Arial 11pt bold center)
- índice 2 → ENDEREÇO (Arial 10pt center #555555)
- índice 3 → SEÇÃO (Arial 11pt bold, space_before=14pt)
- índice 4 → CORPO (Arial 11pt justify, space_before=5pt)
- índice 8 → LISTA (Arial 11pt justify #333333, space_before=4pt)

**Alternativa descartada:** Criar estilos Word programaticamente — frágil, dependente de versão do Word, e o template já tem exatamente o que queremos.

**Alternativa descartada:** Hardcodar valores (Arial, 11pt, etc.) em Python — duplica a fonte da verdade; se o template mudar, o código fica desatualizado.

---

### Decisão 2 — Mapeamento Markdown → Perfil

```
#           → TÍTULO      (índice 0 do template)
##          → SEÇÃO       (índice 3)
###         → SEÇÃO       (índice 3, mesmo perfil)
texto       → CORPO       (índice 4)
- item      → LISTA       (índice 8)
1. item     → LISTA       (índice 8)
--- sig --- → ASSINATURA  (perfil especial)
```

O modelo é instruído a usar `--- assinatura: Nome, Cargo ---` para cada linha do bloco de assinaturas. O script converte isso em: linha horizontal + nome centralizado + cargo centralizado com o mesmo perfil de texto do template.

---

### Decisão 3 — Bloco de assinaturas

O bloco de assinaturas usa parágrafos com:
- Linha `___________` (underscores) com perfil CORPO e alinhamento centralizado
- Nome em negrito com perfil CORPO centralizado
- Cargo com perfil LISTA (menor, cinza) centralizado

O modelo é instruído a incluir ao final:

```
--- assinatura: Fulano de Tal, Síndico ---
--- assinatura: Ciclano, Subsíndico ---
```

---

### Decisão 4 — Negrito inline com perfil de fonte

O `_add_runs` atual aplica `run.bold = True` mas sem copiar o `rPr` do template. O run em negrito deve herdar a fonte Arial e tamanho do perfil do parágrafo, mas com `w:b` ativo. Isso é conseguido copiando o `rPr` do parágrafo-fonte e adicionando `<w:b/>` ao run em negrito.

## Risks / Trade-offs

- **Índices hardcoded do template** → Se o template mudar de estrutura (parágrafos reordenados), os perfis quebram. Mitigação: a função `_extract_profiles` valida que os parágrafos extraídos têm o conteúdo esperado e loga aviso se não baterem.
- **deepcopy de XML pode carregar referências de namespace** → Testar com inspeção Python antes de considerar completo.
- **Modelo pode não seguir o padrão `--- assinatura ---`** → O prompt instrui explicitamente e com exemplo; o parser ignora silenciosamente linhas que não batem com o padrão.
