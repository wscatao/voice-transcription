## ADDED Requirements

### Requirement: Instrução ao modelo para gerar bloco de assinaturas
O prompt de geração de ata SHALL instruir o modelo a incluir um bloco de assinaturas ao final, usando a sintaxe `--- assinatura: Nome Completo, Cargo ---` para cada signatário.

#### Scenario: Modelo gera bloco de assinaturas
- **WHEN** a transcrição menciona síndico, subsíndico ou membros do conselho
- **THEN** o modelo SHALL incluir ao final da ata linhas no formato `--- assinatura: Nome, Cargo ---` para cada pessoa identificada

#### Scenario: Bloco de assinaturas como seção final
- **WHEN** o modelo gera o conteúdo da ata
- **THEN** o bloco de assinaturas SHALL aparecer após a seção de encerramento

### Requirement: Renderização do bloco de assinaturas no .docx
O sistema SHALL converter cada linha `--- assinatura: Nome, Cargo ---` em um bloco visual com linha de assinatura, nome e cargo.

#### Scenario: Linha de assinatura renderizada
- **WHEN** o parser encontra `--- assinatura: Maria Silva, Síndica ---`
- **THEN** o documento SHALL conter, nessa ordem:
  - Um parágrafo com `_________________________` (underscores) centralizado, com perfil CORPO
  - Um parágrafo com `Maria Silva` em negrito, centralizado, com perfil CORPO
  - Um parágrafo com `Síndica` sem negrito, centralizado, com perfil LISTA

#### Scenario: Múltiplos signatários
- **WHEN** o conteúdo tem 3 linhas `--- assinatura ---`
- **THEN** o documento SHALL conter 3 blocos de assinatura, cada um com linha + nome + cargo

#### Scenario: Espaçamento entre blocos de assinatura
- **WHEN** múltiplos blocos de assinatura são gerados
- **THEN** cada bloco SHALL ter espaço antes (space_before≥12pt) para separação visual adequada
