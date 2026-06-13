## 1. Extração de perfis de formato do template

- [x] 1.1 Implementar `_extract_profiles(template_doc)` que lê parágrafos por índice e retorna dict com TÍTULO(0), SUBTÍTULO(1), ENDEREÇO(2), SEÇÃO(3), CORPO(4), LISTA(12)
- [x] 1.2 Implementar `_copy_para_format(src_para, dst_para)` usando deepcopy de `w:pPr` do parágrafo-fonte para o parágrafo-destino

## 2. Renderização de parágrafos com perfis

- [x] 2.1 Reescrever `_add_paragraph(doc, text, profile)` para aceitar um perfil (parágrafo do template) em vez de um nome de estilo Word, aplicando `_copy_para_format`
- [x] 2.2 Reescrever `_add_runs(paragraph, text, src_run)` para copiar o `w:rPr` do run-fonte ao inserir cada run, adicionando `<w:b/>` nos trechos negritados
- [x] 2.3 Reescrever `_fill_from_markdown(doc, markdown, profiles)` para mapear elementos Markdown aos perfis: `#`→TÍTULO, `##/###`→SEÇÃO, texto→CORPO, `-/*/N.`→LISTA
- [x] 2.4 Remover toda referência a `doc.styles["Heading 1"]`, `doc.styles["Heading 2"]`, `doc.styles["Heading 3"]` e `doc.styles["List Paragraph"]` do pipeline

## 3. Bloco de assinaturas

- [x] 3.1 Implementar `_render_signature_block(doc, name, role, profiles)` que insere: linha de underscores centralizada (perfil CORPO), nome em negrito centralizado (perfil CORPO), cargo centralizado (perfil LISTA)
- [x] 3.2 Adicionar ao parser de `_fill_from_markdown` detecção de `--- assinatura: Nome, Cargo ---` e chamada a `_render_signature_block`

## 4. Atualização do prompt

- [x] 4.1 Atualizar `build_ata_prompt` para instruir o modelo a incluir ao final do texto linhas `--- assinatura: Nome Completo, Cargo ---` para cada signatário identificado na transcrição

## 5. Integração e cleanup

- [x] 5.1 Atualizar `clone_template_with_content` para chamar `_extract_profiles(template_doc)` e passar os perfis para `_fill_from_markdown`
- [x] 5.2 Adicionar `import copy` ao `generate-docs.py` (necessário para deepcopy de XML)
- [x] 5.3 Verificar que o documento gerado não tem parágrafos duplicados e que o timbrado é preservado
