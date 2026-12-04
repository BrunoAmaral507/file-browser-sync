# Arquitetura

## Visão geral

```
Frontend Vue3 (web) / Apps Flutter (desktop, mobile)
        │  HTTPS, API única do produto
        ▼
Backend Go (fork do filebrowser)  ──subprocesso + REST local (socket unix)──▶  Syncthing (sidecar)
        │                                                                            │
        └── bbolt (usuários, arquivos, + buckets sync_*)                    TLS P2P nativo
                                                                              com outros dispositivos
```

Syncthing nunca é exposto a usuários/apps — o backend traduz pastas, dispositivos, progresso e
conflitos para um vocabulário e API próprios. Desktop roda um Syncthing real local (sync contínuo),
em Linux e Windows — o mesmo app e o mesmo protocolo Dart↔nativo nos dois, só o lado nativo muda
(`docs/decisoes/app-windows.md`); mobile sincroniza via upload/polling na API do produto (sem
Syncthing local, inviável em background no Android/iOS), com a mesma UX de "escolher pasta local ↔
pasta do servidor".

## Adaptação do isolamento multiusuário

O produto é **single-tenant multiusuário simples** — sem a camada multi-tenant do
`docs/padroes-base/BASE-DE-PROJETO.md`. A invariante de isolamento é `OwnerUserID` em vez de
`tenant_id`, apoiada no campo `User.Scope` que o filebrowser já tem nativamente (raiz de arquivos
do usuário). Uma função central por domínio (`sync.ForUser(userID)`, `quota.ForUser(userID)`) é o
único caminho de leitura/escrita — nunca um filtro manual espalhado pelos handlers.

## Armazenamento em `/mnt` e coexistência com Samba

Os dados vivem em discos externos montados em `/mnt`, hoje compartilhados via Samba para acesso
Windows, em paralelo ao Nextcloud atual (ambos leem os mesmos arquivos reais, sem duplicar em
banco). O produto mantém esse padrão: `Scope` de cada usuário aponta direto pra pasta real —
Samba continua como único canal de rede Windows, nenhum FTP/SFTP/SMB é adicionado ao produto.

Cuidado operacional: o Syncthing exige um arquivo-marcador `.stfolder` na raiz de cada pasta
observada antes de sincronizar. Isso é a proteção nativa contra "disco desmontado → pasta parece
vazia → Syncthing entende como apagamento em massa e propaga pros outros dispositivos". O
`syncthingmgr` deve pausar a pasta e alertar o admin se o marcador sumir, nunca deixar o Syncthing
decidir sozinho.

## Por que Syncthing como subprocesso, não biblioteca Go

Os pacotes internos do Syncthing (`lib/config`, `lib/model`, `lib/api`) são feitos para uso
exclusivo do próprio `cmd/syncthing`, sem contrato de estabilidade entre versões menores. Embutir
no mesmo processo do backend significaria compartilhar memória e domínio de falha — um panic no
motor de sync derrubaria a API de arquivos. Rodar como subprocesso + REST local (como a própria GUI
oficial do Syncthing faz) isola falhas e é o modo como o Syncthing foi desenhado para ser
controlado. Detalhe completo: `docs/decisoes/fork-e-sync.md`.

## Repositório: cópias independentes, sem submodule

`server/` (derivado do File Browser) e `third_party/syncthing/` (Syncthing `v2.1.7`, intocado) são
pastas comuns dentro do repositório — começaram como clones/submodules e viraram cópias próprias
em 2026-10-27. O build não busca nada nos repositórios originais; versões novas deles só entram se
trouxermos de propósito. O binário do Syncthing é sempre compilado a partir dessa cópia (nunca
baixamos binário pronto do GitHub Releases). Créditos no `NOTICE`; detalhes em
`docs/decisoes/estrutura-de-pastas.md`.

## API unificada

**Reaproveitado do filebrowser sem alteração**: `/api/login`, `/api/renew`, `/api/users*`,
`/api/resources*`, `/api/tus*` (upload resumível, também usado pelo auto-upload mobile),
`/api/shares*`. `/api/signup` desabilitado por padrão (cadastro só via admin).

**Domínio novo `/api/sync/*`** (pacote `server/sync/`, único ponto tocado do upstream é o
registro do subrouter em `server/http/http.go`):

| Área | Endpoints |
|---|---|
| Pastas | `GET/POST /api/sync/folders`, `GET/PUT/DELETE /api/sync/folders/{id}`, `POST .../pause\|resume`, `GET .../status`, `GET .../conflicts` + `POST .../conflicts/{id}/resolve`, `GET .../versions` + `POST .../versions/restore` |
| Dispositivos | `POST /api/sync/devices/pairing-code` (token opaco, TTL 10min) → `POST /api/sync/devices/pair` (única chamada onde o Device ID real circula) → `GET/DELETE /api/sync/devices*` |
| Eventos | `GET /api/sync/events` (WebSocket, traduzido de `/rest/events` do Syncthing) |
| Mobile | `GET /api/sync/mobile/manifest`, upload via `/api/tus`, `POST /api/sync/mobile/folders/{id}/auto-upload` |
| Admin | `GET /api/sync/engine/status\|logs`, `POST /api/sync/engine/restart` |

Modo da pasta: `bidirecional | somente-envio | somente-recepcao`, mapeando 1:1 para
`sendreceive|sendonly|receiveonly` do Syncthing (tradução em `server/sync/translate.go`).

## Cota por usuário

Aplicada em nível de aplicação (`server/quota/`), não de filesystem — os discos externos
variam de formato/mount, cota nativa (XFS project quota etc) não é confiável nesse cenário. Estende
o cálculo de uso que o filebrowser já expõe em `/api/usage`, com um campo novo `User.QuotaBytes`;
upload é recusado com erro claro ao ultrapassar.

## Modelo de dados novo

bbolt, buckets `sync_*`, isolados como módulo autossuficiente: `SyncFolder`, `DeviceLink`,
`PairingToken`, `SyncEvent`, `MobileUploadCursor` — todos com `OwnerUserID`.

## Frontend e apps

Ver `docs/PADROES_DO_PROJETO.md` para paleta final e convenção de nomenclatura. Web mantém Vue3 do
filebrowser (reskin, não reescrita), com layout e padrões de interação próximos do Nextcloud
(sidebar, barra superior, grid de arquivos, modais) mas paleta de cor própria. Apps Flutter
(desktop + mobile) compartilham pacotes via workspace Melos, com uma interface `SyncEngine` que
tem duas implementações (`SyncthingLocalEngine` no desktop, `ApiPollingEngine` no mobile).

## Roadmap

Ver `docs/roadmap.md`.
