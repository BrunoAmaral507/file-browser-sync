# Padrões do Projeto — Levia (nome placeholder)

Decisões específicas deste projeto, complementares (não duplicando) o kit genérico em
`docs/padroes-base/`. Ver `docs/arquitetura.md` para o desenho completo, `docs/decisoes/` para o
histórico contexto→decisão→porquê de cada escolha, e `docs/revisao-2026-09.md` para a auditoria
completa de código que gerou a última atualização deste arquivo.

## Identidade

- **Nome do produto**: "Levia" — **placeholder**, trocar quando houver nome/marca definitiva.
  Trocar o nome é barato: só afeta o prefixo abaixo e strings de UI, não a arquitetura.
- **Prefixo de componente**: `lv-` (CSS, web) / `Lv` (classes Dart, Flutter).

## Paleta (light/dark) — `design/tokens/tokens.json`, gerada por `design/build-tokens.mjs`

Família azul-ardósia (marca) + verde-pinheiro acinzentado (realce) + âmbar terroso (destaque),
calibrada com contraste AA real (validado nesta auditoria: 5.6–7.2:1 pros pares texto/fundo mais
usados). Layout e padrões de interação seguem referência do Nextcloud (sidebar, barra superior,
grid de arquivos, modais) — a cor é identidade própria, não copiada.

| Token | Papel | Light | Dark |
|---|---|---|---|
| `marcaSuperficie` | Primary — cor de marca | `#3D5A73` | `#4A6C88` |
| `marcaProfunda` | Variante mais escura de marca | `#16222C` | `#1D2731` |
| `marcaTexto` | Marca aplicada a texto | `#2E4A61` | `#8FA9BD` |
| `realce` | Secondary — sucesso/"em dia" | `#2F6B5D` | `#6FA593` |
| `destaque` | Tertiary — aviso/"sincronizando"/"pausado" | `#8C661F` | `#C9A15E` |
| `fundo` | Background | `#F5F6F7` | `#131A20` |
| `texto` | Cor de texto principal | `#1B222A` | `#E7EBEE` |
| `cartao` | Surface/superfície de card | `#FFFFFF` | `#1A2229` |
| `borda` | Borda/divider | `#E2E5E9` | `#2A333C` |
| `mudo` | Texto secundário | `#586470` | `#9AA5B1` |
| `alerta` | Error | `#B3402E` | `#D98F82` |

`hover`/`sombra` existem só como CSS (`rgba`/`box-shadow`), não viram `Color` Dart.

**Pendência conhecida** (`docs/revisao-2026-09.md`): `design/build-tokens.mjs` nunca calcula
`onPrimary`/`onSecondary`/`onTertiary`/`onError`/`onSurface` — o `ColorScheme` do Flutter usa os
defaults fixos (branco no tema claro), que só funcionam porque a paleta atual é escura o
suficiente. Trocar a paleta por uma mais clara no futuro pode deixar texto/ícone ilegível sem
nenhum erro de compilação — calcular `on*` por luminância antes disso acontecer.

Status de sincronização (`SyncStatusVisual`, ver abaixo) sempre com ícone + texto, nunca só cor.

**Como essa paleta chega nas telas existentes do filebrowser (web)**: `design/build-tokens.mjs`
não cria um vocabulário `--marca-*` no CSS do web — ele regenera
`frontend/src/css/_variables.css` **com os mesmos nomes que o app já usa** (`--blue`,
`--background`, `--textPrimary`, etc.), só trocando os valores pela paleta acima (ver
`docs/decisoes/reskin-web.md`). Os nomes `--marca-*`/`tokens.json` continuam sendo a fonte de
verdade e viram os nomes reais de variável Dart (`LvTokens`, em `apps/packages/lv_ui/`), usada
pelos dois apps Flutter via `LvTokens.lightTheme()`/`darkTheme()`.

## Componentes visuais reais (não uma biblioteca própria)

Ao contrário do que uma versão anterior deste arquivo descrevia, **não existe** uma biblioteca de
componentes tipo `.lv-cartao`/`LvCard`/`LvBadge`/`LvModeChip` — o reskin real que emergiu ao longo
do projeto é mais direto:

- **Web**: reaproveita 100% os componentes/classes CSS que o filebrowser já tinha (`.card`,
  `.dashboard`, `ListTile`-equivalentes) — só retintados pela paleta acima. Telas novas (sync)
  seguem o mesmo padrão, sem vocabulário próprio.
- **Flutter (desktop e mobile)**: Material puro (`Scaffold`, `ListTile`, `AppBar`) mais dois
  widgets pequenos, **deliberadamente duplicados** entre os dois apps em vez de promovidos a
  `lv_ui` (cada app tem seu próprio `pubspec`/árvore de widgets; a duplicação é pequena e
  monitorada — ver `docs/revisao-2026-09.md` pra divergência entre as cópias):
  - `FbSyncAppBar` (`apps/{desktop,mobile}/lib/src/widgets/fbsync_app_bar.dart`): barra superior com
    cor de marca sólida (`colorScheme.primary`/`onPrimary`), ícone de nuvem + título — no lugar do
    `AppBar` branco padrão do Material.
  - `SyncFolderIcon`/`SyncStatusVisual`
    (`apps/{desktop,mobile}/lib/src/widgets/sync_status_icon.dart`): ícone de pasta com selo de
    status colorido sobreposto — verde "em dia"/"ativa", laranja "pausada"/"sincronizando",
    vermelho "erro" (só no desktop; o mobile usa `PollingSyncEngine` sem feed de eventos em tempo
    real, então só distingue pausada/ativa). Sempre ícone + rótulo de texto junto, nunca só cor.

## Sistema de prompts (web)

Nunca `window.confirm`/`alert`/`prompt` — trava a aba inteira sob automação de browser e é
inconsistente visualmente. Sempre `layoutStore.showHover({ prompt: "<nome>", props, confirm })`,
componente `.card.floating` registrado em `components/prompts/Prompts.vue`. Confirmação
destrutiva genérica: `ConfirmAction.vue` (recebe `message` já traduzida). Toasts via
`$showError`/`$showSuccess` injetados, nunca `alert()`.

`ContextMenu.vue` fecha ao clicar fora via listener global no `document`, adicionado/removido por
um `watch`. **Qualquer botão que abre/fecha esse menu clicando nele mesmo precisa de
`@click.stop`**, senão sofre uma race condition real já encontrada e corrigida uma vez
(`NewButton.vue`): o listener é adicionado/removido com um microtask de atraso, e um reclique
rápido no próprio trigger pode cair no meio do ciclo anterior, causando duplo-toggle silencioso.

## Backend Go — convenções de `sync`/`syncthingmgr`/`quota`

- Toda leitura/escrita do domínio `sync` passa por `Storage.ForUser(ownerUserID)` (`UserScoped`) —
  nunca acesso direto ao backend de storage. É o mecanismo de isolamento por dono (projeto
  single-tenant multiusuário, isolamento por `OwnerUserID`, não `tenant_id`).
- Toda chamada ao Syncthing real passa por `stAPI` (`sync/stclient.go`) — ponto único de tradução
  pro vocabulário JSON do Syncthing; nunca HTTP direto de outro lugar do pacote.
- Device ID real de um dispositivo pareado nunca é exposto em resposta de API (`redactDevice`,
  chamado explicitamente em cada call site — não é imposto pelo compilador, é uma convenção a
  lembrar). Folder ID, ao contrário, é exposto de propósito (o cliente precisa dele pra registrar
  a pasta no Syncthing local dele).
- Normalização "≤0 vira default" (ex.: `VersionsToKeep`, `MaxConflicts`) só acontece na criação ou
  no catch-up de startup, **nunca** numa edição explícita do usuário — permite que `0` seja uma
  escolha válida quando `0` tem significado real no Syncthing (ex.: `MaxConflicts=0` = nenhuma
  cópia de conflito).
- Erros de storage/Syncthing sempre envolvidos com `fmt.Errorf("contexto: %w", err)`, nunca
  engolidos silenciosamente.
- Testes do pacote `sync`/`syncthingmgr` rodam contra um Syncthing real (subprocesso de verdade),
  não mocks — mesmo padrão nos pacotes Flutter (`lv_api_client`, `lv_sync_engine`, `apps/*`),
  sempre com `@Skip`/tag condicional + instrução de como rodar explicitamente contra o ambiente
  real (nunca mockando o subprocesso ou o backend).

## Flutter — convenções compartilhadas entre desktop e mobile

- Gerenciamento de estado: `StateNotifierProvider` (Riverpod) + `ConsumerStatefulWidget` em toda
  tela — nenhum uso misto de `Provider`/`ChangeNotifierProvider`.
- Todo `IconButton` tem `tooltip` — convenção obrigatória, não só recomendação.
- Estado de sincronização mutado in-place (campos de uma classe de estado mutados diretamente, não
  reatribuídos) é o padrão em `PollingSyncEngine`/`PhotoSyncEngine` (mobile) — implícito, fácil de
  quebrar sem perceber se um engine novo passar a retornar um novo objeto em vez de mutar.
- Modelos do `lv_api_client` seguem `factory X.fromJson` + campos `final` + `?? default` pra
  campos opcionais. Uma exceção própria por client (`LvApiException`, `SyncthingEngineException`).
  Enums que espelham valores do backend Go usam `wireValue`/`fromWire` (nunca comparação de string
  crua espalhada pelo código).

## Modelo de usuários

Multiusuário simples — sem multi-tenant. Isolamento por `OwnerUserID` (não `tenant_id`), apoiado
no `User.Scope` que o filebrowser já tem nativamente.

## Armazenamento

`Scope` de cada usuário aponta pra pasta real em disco (discos externos montados em `/mnt`).
Nenhum servidor FTP/SFTP/SMB embutido — Samba (já existente) continua sendo o único canal de rede
Windows. Toda `SyncFolder` precisa do marcador `.stfolder` ativo (proteção contra disco
desmontado); o app mobile usa um marcador próprio equivalente (`.fbsync-sync-marker`), já que não
tem Syncthing local pra fazer essa checagem do lado do aparelho.

## Cota por usuário

Aplicada em nível de aplicação (`server/quota/`), campo `User.QuotaBytes`, nunca cota nativa
de filesystem. **Pendência conhecida** (`docs/revisao-2026-09.md`): o check de cota antes do
upload não reserva bytes, então uploads concorrentes do mesmo usuário perto do limite podem todos
passar simultaneamente e estourar a cota — não é só um problema de cache, falta uma primitiva de
reserva.

## Topologia de sincronização

Cliente-servidor (hub-and-spoke), igual Nextcloud — não uma malha P2P nativa do Syncthing entre os
dispositivos do mesmo usuário, mesmo usando o protocolo Syncthing de verdade por baixo. Dois
dispositivos do mesmo usuário nunca sincronizam diretamente entre si, só via o servidor sempre-on
como intermediário. Detalhe completo em `docs/decisoes/fork-e-sync.md`.

## Regra de vocabulário

Syncthing nunca aparece em nome de variável/tela/string voltada ao usuário, nem em nenhuma stack
de frontend — só nos nomes internos de `server/syncthingmgr/` (infraestrutura, não UI).
