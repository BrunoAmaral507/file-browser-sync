# Decisão: workspace Dart nativo em vez de Melos

**Contexto**: o plano original (`docs/arquitetura.md`) previa um workspace Flutter gerenciado por
Melos, ferramenta comum para monorepos de múltiplos pacotes Dart/Flutter.

**Decisão**: usar o suporte nativo de workspace do Dart (`workspace:` em `apps/pubspec.yaml`,
`resolution: workspace` em cada pacote membro), disponível desde o Dart 3.6 — a versão instalada
(3.13.1) já suporta.

**Por quê**: Melos existe principalmente para publicar múltiplos pacotes com versionamento
sincronizado e rodar scripts em lote — nenhum dos dois é necessidade deste projeto (não publicamos
pacotes no pub.dev). O ganho real que interessava (resolução compartilhada, dependência local entre
pacotes do monorepo sem `path:` manual) já vem de graça no workspace nativo do Dart. Menos uma
ferramenta externa pra instalar/aprender, consistente com a prioridade de leveza do produto.

**O que foi descartado**: Melos — descartado só porque o Dart já resolve o problema que ele
resolveria aqui, não por Melos ser ruim.

## Estrutura resultante

```
apps/
├── pubspec.yaml           ← raiz do workspace (workspace: [...])
├── pubspec.lock            ← lockfile único, compartilhado por todo o workspace
├── packages/
│   ├── lv_ui/              ← tema (design/tokens/tokens.json → lv_tokens.g.dart)
│   └── lv_api_client/      ← cliente HTTP (auth, arquivos, sincronização)
└── apps/
    └── desktop/            ← app Flutter Windows/Linux (Fase 3)
```

`lv_sync_engine` (interface `SyncEngine` + `SyncthingLocalEngine`/`ApiPollingEngine`) e
`apps/mobile/` ainda não existem — entram quando a Fase 3 (sync real no desktop) e a Fase 4
(mobile) forem implementadas.

## `lv_api_client`: espelha o backend endpoint por endpoint

Cada método de `AuthApi`/`FilesApi`/`SyncApi` corresponde a exatamente um handler em
`server/http/{auth,resource,sync_handlers}.go` — os nomes de campo dos modelos Dart
(`LvSyncFolder`, `LvDeviceLink`, `LvEngineStatus`) usam as mesmas chaves JSON que o backend produz,
verificado com um teste de integração real contra o container Docker local (não só teste de
unidade com JSON mockado) — ver `apps/packages/lv_api_client/test/integration_test.dart`.
