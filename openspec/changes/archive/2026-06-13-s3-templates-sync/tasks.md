## 1. Script manage-templates.py

- [x] 1.1 Criar `manage-templates.py` com subcomandos `upload`, `download` e `list` via `argparse`
- [x] 1.2 Implementar subcomando `upload`: faz upload de `input/ata_reuniao.docx`, `input/resumo_reuniao.docx` e `input/timbre.png` para `s3://<bucket>/templates/`, exibindo progresso por arquivo
- [x] 1.3 Implementar subcomando `list`: lista os objetos em `s3://<bucket>/templates/` com nome, tamanho em KB e data de última modificação
- [x] 1.4 Implementar subcomando `download`: baixa todos os templates do S3 para `input/`; aceita `--force` para sobrescrever arquivos existentes
- [x] 1.5 Tratar `NoCredentialsError` e `ClientError` com mensagens de erro claras e exit code 1

## 2. Auto-download em generate-docs.py

- [x] 2.1 Extrair constantes de templates para `generate-docs.py`: lista de `(local_path, s3_key)` com os três arquivos de template
- [x] 2.2 Implementar função `ensure_templates(letterhead_path)` que verifica existência local de cada template e baixa do S3 se ausente, criando `input/` se necessário
- [x] 2.3 Chamar `ensure_templates()` no início de `main()`, antes de qualquer validação de argumentos ou chamada de API
- [x] 2.4 Exibir log informativo ao baixar cada template e erro claro se o download falhar

## 3. Validação

- [x] 3.1 Executar `uv run manage-templates.py upload` e confirmar que os três arquivos aparecem no S3 sob `templates/`
- [x] 3.2 Renomear temporariamente `input/ata_reuniao.docx` e executar `generate-docs.py --use-cached` para confirmar que o download automático funciona
- [x] 3.3 Executar `uv run manage-templates.py list` e verificar a saída com nome, tamanho e data
