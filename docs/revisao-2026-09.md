# Revisão de projeto — setembro/2026

Auditoria completa (100% do código próprio do produto — não o `filebrowser` upstream herdado, que
está em modo manutenção e tem seu próprio processo de segurança via GHSA), seguindo o prompt de
`docs/padroes-base/REVISAO-DE-PROJETO.md`. Cobertura: backend Go (`sync/`, `syncthingmgr/`,
`quota/`, handlers HTTP de sync), frontend Vue (feature de sincronização + reskin visual), os dois
apps Flutter (desktop e mobile) e os pacotes compartilhados (`lv_api_client`, `lv_sync_engine`,
`lv_ui`, pipeline de tokens de design). Total: ~75 arquivos, ~12.500 linhas.

**Atualização**: **os 35 achados estão corrigidos** (desde 2026-11-11), cada um com teste de
regressão que falha sem o fix e passa com ele — exceto #32, cuja própria natureza (nenhuma
janela real de efeito observável) não permite um teste que discrimine honestamente "com" vs
"sem" a correção; justificado no próprio item — e exceto as duas chamadas de tela do #27,
cuja prova é a execução no emulador (os streams que elas passaram a usar têm teste próprio
em `lv_api_client/test/upload_stream_test.dart`). Os cinco que ficaram adiados por um tempo
(#24, #25, #27, #30, #31) saíram da lista em quatro datas diferentes; o motivo de cada um e o
que o fechou estão no próprio item.

## Reconciliação com o código — 2026-10-28

As Partes 2 e 4 nunca tinham sido conferidas contra o código depois de escritas, e boa parte delas
já não era verdade: foram sendo resolvidas de passagem nas rodadas seguintes, sem ninguém voltar
aqui para marcar. Esta seção é essa conferência, item a item. **A lista abaixo substitui a leitura
direta das Partes 2 e 4** — o texto original fica como registro do que se via em setembro.

### Já feito (não refazer)

| Item | Onde se vê hoje |
|---|---|
| P2 alta — rótulos visíveis no login web | `Login.vue:21-62`, um `<label for>` por campo, sem placeholder; o bloco de erro tem `role="alert"` (`:16`) |
| P2 alta — "Sincronizar agora" por pasta sem spinner | é do **Android**, não do desktop: `mobile/.../sync_folders_screen.dart:52-55,570-583` (`_syncingId`), e o subtítulo vira "Sincronizando…" |
| P2 alta — selo "Ativa" mascarando falha | virou cascata em `mobile/.../sync_status_icon.dart:29-77`, com "Erro na última sincronização" vindo de `SyncFolderState.lastSyncFailed` |
| P2 média — "criar conta/entrar" sem teclado | é `<button type="button">` em `Login.vue:79-86` |
| P2 média — card do login sem rolagem | `#login` tem `overflow-y: auto` e o card é `position: static` (`login.css:7-15,71-80`) |
| P2 média — `PasswordInput.vue` sem label | aceita `label`/`inputId`, com `aria-label` de reserva (`PasswordInput.vue:5,9,14,44-58`) |
| P2 média — senha do login desktop sem mostrar/ocultar | `login_screen.dart:224-236` |
| P2 baixa — abas do `DetailsPanel.vue` sem ARIA | `role="tablist"`/`role="tab"`/`aria-selected`/`role="tabpanel"` (`DetailsPanel.vue:34-56`) |
| P2 baixa — tamanho de versão em bytes crus | passa por `filesize()` (`SyncFolderVersions.vue:32,59`) |
| P2 baixa — campos do login desktop sem `autofillHints` | `login_screen.dart:206,238`, dentro de um `AutofillGroup` (`:133`) |
| P4 inc. nº 1 — confirmar "Descartar"/"Restaurar" no desktop | `sync_conflicts_screen.dart:226-266` e `sync_versions_screen.dart:102-134` |
| P4 inc. nº 2 — spinner no "Sincronizar agora" | mesmo item da P2 alta acima |
| P4 inc. nº 6 — última sincronização por pasta no mobile | persistida (`sync_state_store.dart:73-87`) e exibida (`sync_folders_screen.dart:24-25,508`) |
| P4 novo nº 1 — `PairDevice.vue` sem polling | faz polling de 3 s comparando `listDevices()`, limpo no unmount (`PairDevice.vue:117-120,147,152`) |

### Caducou (a coisa não existe mais)

- **P2 baixa — ícone de nuvem repetido na `LeviaAppBar`**: o widget hoje é `FbSyncAppBar` e não
  desenha nuvem nenhuma (`widgets/fbsync_app_bar.dart:29-57`); `LeviaAppBar` não existe no repo.
- **P2 baixa / P4 novo nº 6 — ícones por tipo de arquivo no navegador do desktop** e
  **P2 média / P4 inc. nº 9 — breadcrumb clicável**: o app desktop não tem mais navegador de
  arquivos; a tela foi removida de propósito (Fase 3 — "o app desktop não deve servir para navegar
  em pastas").
- **#25 (achado baixo adiado) — cobertura de teste de widget do desktop**: era dado como inviável
  sem um refactor de injeção de dependência. Vale menos do que parecia — `test/account_devices_test.dart`
  (2026-10-28) pumpa a `AccountScreen` inteira com um mock do canal
  `plugins.flutter.io/path_provider` e uma superfície maior que os 800x600 padrão. Não é refactor
  nenhum.

### Ainda aberto, de verdade

**Conferido de novo em 2026-11-11** — cinco dos oito itens abaixo já estavam resolvidos e ninguém
tinha voltado aqui para marcar, como aconteceu com as Partes 2 e 4. Quem for responder "o que
falta?" a partir deste arquivo precisa reconferir antes: a lista envelhece sozinha.

Fechados desde a escrita:

- **Android não avisa falha em segundo plano** (era o nº 1). `background_sync.dart` grava cada
  passada em `SyncFailureNotice().record(...)` e uma sequência de falhas vira notificação no
  celular, uma vez — inclusive a falha parcial (cota cheia, nome recusado) que não chega a lançar.
- **Auto-upload só de fotos, nunca de vídeos** (era o nº 2). Caducou: o backup de galeria pelo
  MediaStore saiu inteiro em 2026-10-31 (`docs/decisoes/remover-backup-de-fotos.md`).
- **Lista de dispositivos da web não atualiza sozinha** (era o nº 4). `SyncDevices.vue` recarrega
  em silêncio a cada 10 s (`pollTimer`), como o `PairDevice.vue` já fazia.
- **Logout do login web sem `role="alert"`** (era o nº 5). `Login.vue:13` tem.
- **`EnsureFolderSyncSettings` sequencial** (era o nº 6). Monta a lista de trabalho e dispara as
  chamadas em paralelo, como o pareamento.

Continua aberto:

1. **`maxConflicts`/`ignoreDelete` só pela web** (era o nº 3, pela metade). `versionsToKeep` saiu
   da conta: virou política do admin (`server/retention`) e o campo da pasta é ignorado. Os outros
   dois seguem sem equivalente nos apps.
2. **Sem mecanismo para dispositivos órfãos** (era o nº 7). `stclient.go` só tem
   `addDevice`/`removeDevice`, sem GET de `/rest/config/devices`: um `DeviceLink` perdido deixa um
   dispositivo no Syncthing do servidor que ninguém mais enxerga nem remove. O estado é real — ver
   a observação 2 do teste ao vivo de 0.3.7 em `docs/roadmap.md`. Listar para o admin é a parte
   fácil; remover sozinho é que não pode ser automático sem risco de tirar um aparelho legítimo.
3. **WebSocket de eventos cobre só pastas, não dispositivos** (era o nº 8). `sync_handlers.go`
   descarta de propósito todo evento sem escopo de pasta — **e isso é uma invariante de
   segurança**, não um descuido: esses eventos podem carregar o Device ID real de um peer, que
   este projeto nunca expõe. Cobrir dispositivos exige um evento próprio, derivado e redigido pelo
   servidor, nunca o repasse do feed do Syncthing.

## Cobertura (arquivos analisados)

**Backend Go** (16): `sync/events.go`, `sync/models.go`, `sync/random.go`, `sync/service.go`,
`sync/service_test.go`, `sync/stclient.go`, `sync/storage.go`, `syncthingmgr/client.go`,
`syncthingmgr/engine.go`, `syncthingmgr/engine_test.go`, `syncthingmgr/events.go`,
`quota/quota.go`, `quota/quota_test.go`, `http/sync_handlers.go`, `http/sync_handlers_test.go`,
`http/http.go` (rotas de sync) e `cmd/root.go` (wiring de sync).

**Frontend Vue** (26): toda a feature de sincronização (`api/sync.ts`, `api/syncEvents.ts`,
`api/syncEngine.ts`, `types/sync.d.ts`, `views/sync/*.vue`, `views/settings/SyncEngine.vue`,
`components/prompts/{NewSyncFolder,PairDevice,ConfirmAction}.vue`) e o reskin visual
(`NewButton.vue`, `PasswordInput.vue`, `Login.vue`, `Profile.vue`, `UserForm.vue`,
`CurrentPassword.vue`, `Share.vue` ×2, `DetailsPanel.vue`, `Settings.vue`, `login.css`,
`Sidebar.vue`, `ContextMenu.vue`).

**App desktop Flutter** (16 — 12 `lib/` + 4 `test/`): `main.dart`, `router.dart`, as 5 telas, `sync/`
(coordinator + resolução do binário do Syncthing), os 2 widgets do reskin, `session_provider.dart`
e os 4 arquivos de teste.

**App mobile Flutter** (19 — 16 `lib/` + 3 `test/`): `main.dart`, `router.dart`, as 3 telas, os 7
arquivos de `sync/` (polling engine, fotos, background, estado), sessão/credenciais, os 2 widgets
do reskin e os 3 arquivos de teste.

**Pacotes compartilhados** (17): `lv_api_client` (9 `lib/` + 2 `test/`), `lv_sync_engine` (2 `lib/`
+ 1 `test/`), `lv_ui.dart`, `design/tokens/tokens.json`, `design/build-tokens.mjs`.

**Fora de escopo desta rodada, deliberadamente**: código herdado do `filebrowser` upstream não
tocado por este produto (já em manutenção, com seu próprio processo GHSA); `router/index.ts` e
`i18n/*.json` do frontend web (não entraram na lista da fatia de revisão); `http/ratelimit.go`,
`http/search.go`, `http/tus_handlers.go` (upstream, sem relação com sync apesar de conter a palavra
"sync" no sentido genérico de `sync.Mutex`/`file.Sync()`).

---

## Parte 1 — Problemas de código

### Críticos

Nenhum encontrado.

### Altos — **os 4 já corrigidos** (ver commits abaixo, todos com teste de regressão)

1. **[CORRIGIDO]** **`server/sync/storage.go:132-145` (`ConsumePairingToken`) — corrida em código de
   pareamento de uso único.** Read-modify-write sem lock: lê o token, checa `Used`/expiração, seta
   `Used=true`, salva — sem exclusão mútua. Duas chamadas concorrentes com o mesmo código (duplo
   clique, retry de rede) podem ambas passar pela checagem antes de qualquer uma gravar, quebrando
   a garantia de uso único. `syncPairDeviceHandler` é o único endpoint de sync sem sessão — exposto
   a isso sem nenhuma outra camada de proteção. **Sugestão**: um `sync.Mutex` no `Storage` cobrindo
   `ConsumePairingToken` inteiro (fluxo de baixa frequência, serializar é barato).

2. **[CORRIGIDO]** **`server/sync/stclient.go:221-250` (`shareFolderWithDevice`) — lost update ao parear dois
   dispositivos quase ao mesmo tempo.** GET+PUT não atômico do config da pasta no Syncthing. Dois
   `PairDevice` concorrentes para o mesmo dono, compartilhando a mesma pasta pré-existente com
   dispositivos diferentes, podem se sobrescrever: o PUT de um apaga o `Devices` que o outro acabou
   de gravar, sem erro nenhum reportado. A paralelização entre pastas feita nesta sessão
   (`errgroup` em `PairDevice`) é segura *entre pastas* (URLs distintas), mas não protege duas
   chamadas de `PairDevice` diferentes contra a mesma pasta. **Sugestão**: mutex por `stFolderID`
   (ou um único mutex global em `stAPI`, dado o volume baixo) envolvendo o GET+PUT inteiro.

3. **[CORRIGIDO]** **`apps/apps/desktop/lib/src/screens/sync_folders_screen.dart:298-374` (`_NewFolderDialog`) —
   botão "Criar" trava desabilitado.** Nenhum `TextField` tem `onChanged` chamando `setState` —
   `TextEditingController` não reconstrói o widget sozinho. Se o usuário preenche nome + pasta no
   servidor e aceita o modo padrão (Bidirecional) sem tocar no dropdown, o botão "Criar" continua
   desabilitado indefinidamente, mesmo com os campos obrigatórios preenchidos. **Sugestão**:
   `onChanged: (_) => setState(() {})` nos dois `TextField`s (nome e pasta no servidor). *(O mesmo
   bug existia também no diálogo equivalente do app mobile — corrigido junto, mesma causa.)*

4. **[CORRIGIDO]** **`apps/apps/desktop/lib/src/sync/sync_coordinator.dart:45,70-80` +
   `apps/apps/desktop/lib/src/session/session_provider.dart:47` — pareamento local não sobrevive a
   troca de servidor.** O marcador de pareamento (`.fbsync-paired-with-server`) não registra *qual*
   servidor foi pareado, só se existe. Logar no servidor A (pareia), sair, e logar num servidor B
   diferente faz `ensureReady()` pular o pareamento (o marcador já existe) — mas o Syncthing local
   nunca chegou a `addDevice` do Device ID de B. Qualquer pasta criada depois é compartilhada com
   um dispositivo que o engine local não reconhece: sincronização falha silenciosamente, sem erro
   visível. **Sugestão**: derivar o `homeDir`/conteúdo do marcador a partir de um identificador do
   servidor (ex.: hash da `serverUrl`), não um caminho fixo global. *(Achado por leitura de código
   e dos próprios comentários dos testes existentes — a correção (`homeDirSuffixForServer`, sha256
   do endereço do servidor) foi testada de forma determinística no nível da função pura, não
   reproduzida ao vivo contra dois containers/servidores reais distintos — ver roteiro de testes
   abaixo pra esse cenário completo.)*

### Médios — **todos os 11 já corrigidos** (ver commits, todos com teste de regressão)

5. **[CORRIGIDO]** **`server/sync/service.go:345-391` (`PairDevice`) — falha parcial deixa dispositivo
   órfão.** Se `addDevice` tiver sucesso mas o compartilhamento de alguma pasta falhar depois, a
   função retorna erro antes de `SaveDevice` — o dispositivo já foi registrado no Syncthing real,
   mas não existe `DeviceLink` no storage, então o dono não consegue ver/revogar esse dispositivo
   pela API. **Sugestão**: mover `SaveDevice` para antes do compartilhamento de pastas.

6. **[CORRIGIDO]** **`server/quota/quota.go:96-111` (`CheckBeforeWrite`) — sem reserva contra uploads
   concorrentes.** Check-then-act sem lock cobrindo o intervalo até a escrita real. N uploads
   concorrentes do mesmo usuário, cada um abaixo do limite individualmente, podem todos passar no
   check simultaneamente e o uso final ultrapassar a cota. **Sugestão**: mecanismo de reserva por
   usuário, ou serializar check+escrita por usuário.

7. **[CORRIGIDO]** **`server/frontend/src/components/Sidebar.vue:175-194` (`fetchUsage`) — erro real
   engolido.** `try { ... } finally { return Object.assign(...) }` sem `catch` — um `return` dentro
   de `finally` suprime qualquer exceção do `try`. Se `api.usage()` falhar por um motivo real (não
   só abort), a sidebar mostra "0 B de 0 B" sem nenhum aviso. **Sugestão**: `catch` tratando erro
   real separado de `AbortError`, sem `return` dentro do `finally`.

8. **[CORRIGIDO]** **`server/frontend/src/views/Login.vue:102-119` — falha de rede no login fica muda.** O
   `catch` só trata `StatusError`; qualquer outro erro (rede caída, falha de reCAPTCHA) não mostra
   nenhuma mensagem — o formulário parece simplesmente não fazer nada. **Sugestão**: `else {
   $showError(e) }` no catch.

9. **[CORRIGIDO]** **`apps/apps/desktop/lib/src/widgets/sync_status_icon.dart:33-49` × `sync_folders_screen.dart`
   — selo de status acoplado a texto em português por acidente.** O `switch` do selo compara contra
   strings já traduzidas (`'sincronizando'`, `'escaneando'`) vindas de um mapa em outro arquivo.
   Editar um rótulo em `_folderStateLabels` sem lembrar do `switch` faz esse estado cair
   silenciosamente no `default` (ícone cinza "Aguardando"), sem erro de compilação. **Sugestão**:
   mapear direto do estado bruto do Syncthing (inglês) pro visual, derivando o rótulo português do
   mesmo mapa único.

10. **[CORRIGIDO]** **`apps/apps/desktop/lib/src/screens/sync_conflicts_screen.dart:94-97` e
    `sync_versions_screen.dart:98-101` — ações destrutivas sem confirmação.** "Descartar" (perde a
    cópia de conflito) e "Restaurar" (sobrescreve o arquivo atual) não pedem confirmação, ao
    contrário de "Parar de sincronizar" no mesmo app. **Sugestão**: mesmo diálogo de confirmação já
    usado em `_confirmDelete`.

11. **[CORRIGIDO]** **`apps/apps/mobile/lib/src/sync/sync_state_store.dart:82-94` — estado corrompido derruba
    sincronização pra sempre.** `save()` escreve direto no arquivo final (sem write-to-temp+rename)
    — um isolate do WorkManager morto no meio da escrita pode truncar o arquivo. `load()` não
    envolve o `jsonDecode` em try/catch: um arquivo corrompido faz toda sincronização futura
    (foreground e background) falhar permanentemente. **Sugestão**: escrever em `.tmp` +
    `rename()`; tratar erro de parse como "sem estado salvo" em vez de propagar.

12. **[CORRIGIDO]** **`apps/apps/mobile/lib/src/sync/sync_coordinator.dart:71-79` (`deleteFolder`) — ordem de
    operações ao contrário.** Remove o vínculo local e salva estado ANTES de chamar
    `syncApi.deleteFolder`. Se a chamada ao servidor falhar, a pasta continua existindo no servidor
    mas o app já esqueceu o vínculo local — religar depois vira um re-upload completo.
    **Sugestão**: só apagar o estado local depois que a chamada ao servidor tiver sucesso.

13. **[CORRIGIDO]** **`apps/apps/mobile/`, selo "Ativa" nunca reflete falha real.** O selo verde só significa "não
    pausada", nunca o resultado da última sincronização de verdade — uma falha silenciosa em
    background (`background_sync.dart` só loga via `developer.log`, nunca visível ao usuário) deixa
    a pasta com selo verde mesmo sincronizando errado há dias. **Sugestão**: persistir
    resultado/timestamp da última tentativa e refletir um terceiro estado visual (erro) no selo.

14. **[CORRIGIDO]** **`design/build-tokens.mjs:131-155` — cores `on*` não calculadas, dependem do default do
    Flutter.** `ColorScheme.light()`/`.dark()` recebem `primary`/`secondary`/`tertiary`/`error`,
    mas nunca `onPrimary`/`onSecondary`/etc. — ficam no default fixo do Flutter (branco no tema
    claro), que só funciona hoje porque a paleta atual é escura o bastante. `LeviaAppBar` (desktop
    e mobile) depende de `colorScheme.onPrimary` pro texto/ícone. Se a paleta placeholder for
    trocada por uma mais clara, texto pode ficar ilegível sem nenhum erro de compilação.
    **Sugestão**: calcular `on*` por luminância de cada cor no próprio gerador.

15. **[CORRIGIDO]** **`apps/packages/lv_api_client/lib/src/api_client.dart` + `files_api.dart` — nomes de
    arquivo/pasta não codificados na URL.** `path` é concatenado cru em `Uri.parse`, sem
    `Uri.encodeComponent` por segmento — um nome com `#`/`?`/`%` é mal interpretado. **Sugestão**:
    codificar cada segmento do path em `FilesApi`.

### Baixos

16. **[CORRIGIDO]** **`server/sync/random.go:20-22`** — comentário diz "alfabeto estilo
    Crockford", mas o código usa `base32.StdEncoding` (alfabeto padrão, com I/O/L ambíguos de
    verdade). Comentário incorreto, sem impacto funcional. Corrigido implementando o alfabeto
    Crockford de verdade (`0123456789ABCDEFGHJKMNPQRSTVWXYZ`, exclui I/L/O/U).
17. **[CORRIGIDO]** **`server/http/sync_handlers.go:503-506`** — comentário diz que
    `syncPairingCodeHandler` é "o único endpoint de `/api/sync/devices/*` que exige sessão" — o
    oposto do real: é o único que **não** exige (`syncDevicesHandler`/`syncDeviceDeleteHandler`
    exigem `withUser`). Comentário corrigido.
18. **[CORRIGIDO]** **`server/sync/stclient.go:114-123` (`modeFromSyncthingType`)** — função
    nunca chamada em lugar nenhum (código morto), ou lacuna real (nada lê o `Type` de volta pra
    detectar drift). Removida (código morto confirmado, sem chamadores em todo o repo).
19. **[CORRIGIDO]** **`server/syncthingmgr/engine.go:430-452`** — janela cosmética onde
    `Status()` pode reportar "ativo" com o processo já morto, por microssegundos, até o loop
    `supervise` atualizar o estado. Corrigido atualizando `e.state` na mesma seção crítica que já
    limpa `e.cmd`/`e.lastErr` nas três ramificações de término.
20. **[CORRIGIDO]** **`apps/apps/desktop/lib/src/screens/sync_versions_screen.dart:97`** — mostra
    `'${v.size} bytes'` cru em vez de reusar `_formatSize` já existente no mesmo app. Já havia sido
    corrigido incidentalmente junto do achado #10 (mesma tela).
21. **[CORRIGIDO]** **`apps/apps/desktop/lib/src/router.dart` + `main.dart:61-67`** —
    `buildRouter(ref)` recria o `GoRouter`/listener a cada `build()`; inofensivo hoje (o widget
    nunca reconstrói), mas frágil se um `ref.watch` for adicionado depois. Corrigido convertendo
    `LeviaDesktopApp` pra `ConsumerStatefulWidget` com `_router` memoizado em `late final`.
22. **[CORRIGIDO]** **`apps/apps/desktop/lib/src/sync/sync_coordinator.dart:53-81`
    (`ensureReady`)** — sem proteção de reentrância; não exercitado hoje (só uma chamada no
    `initState`). Corrigido com memoização em `_ensureReadyInFlight`, mesmo padrão usado em
    outros pontos do projeto.
23. **[CORRIGIDO]** **`apps/apps/desktop/lib/src/screens/sync_folders_screen.dart`** — navega pra
    conflitos/versões via `Navigator.push`, enquanto o resto do app usa `go_router`/`context.go` —
    duas formas de navegar coexistindo sem motivo aparente. Migrado pra `context.push(...)` com
    rotas filhas de `/sincronizacao` em `router.dart`.
24. **`apps/apps/desktop/lib/main.dart:39-43`** — SIGTERM só tratado fora do Windows; fechar a
    janela pelo "X" no Windows provavelmente vaza o subprocesso do Syncthing local (mesma classe de
    bug já corrigida pro Linux). Já é gap conhecido (`docs/roadmap.md`: "Suporte Windows não
    testado"). **Corrigido em 2026-10-26**, numa máquina Windows 11 real: o papel do SIGTERM lá é
    de `WM_QUERYENDSESSION` no runner (`windows/runner/flutter_window.cpp`), que dispara o mesmo
    evento `quitRequested` da bandeja e do `--quit` e segura o desligamento com
    `ShutdownBlockReasonCreate` enquanto o Syncthing para; o "X" nunca fecha o processo sem passar
    pelo Dart (`WM_CLOSE` → `closeRequested`). Ver `docs/decisoes/app-windows.md`.
25. **Cobertura de teste, app desktop** — nenhuma das 5 telas tem teste de widget; o bug #3 acima é
    exatamente o tipo de coisa que um teste de widget pegaria. **Adiado deliberadamente**: as 5
    telas dependem hoje de `SyncCoordinator` instanciado diretamente (sem injeção de dependência),
    o que exigiria um refactor maior (abstrair a coordenação atrás de uma interface/provider
    substituível em teste) antes de qualquer teste de widget isolado ser viável — escopo maior que
    os demais itens desta lista, fica para uma sessão dedicada.
26. **[CORRIGIDO]** **`apps/apps/mobile/lib/src/sync/polling_sync_engine.dart:263-277`** — sem
    validação contra `/`/`..` no nome de arquivo vindo da listagem remota antes de montar o
    caminho local. Superfície de ataque baixa hoje (servidor é o próprio backend autenticado), mas
    sem validação nenhuma. Corrigido rejeitando qualquer nome remoto contendo `/` ou igual a `..`
    em `_scanRemote`.
27. **[CORRIGIDO]** **`apps/apps/mobile/`** — `_upload`/`_download` carregavam o arquivo inteiro
    em memória antes de enviar. O motor de sincronização foi o primeiro a sair disso
    (`FilesApi.uploadStream`/`rawStream` + `PollingSyncEngine._upload`/`_download`, com nome
    temporário para um download cortado no meio não virar arquivo bom). **Em 2026-11-11 saiu o
    resto**: "Arquivos do servidor" abria um arquivo com `raw()` (tudo em memória, direto para
    `writeAsBytes`) e o "Enviar ao servidor" devolvia com `readAsBytes()`. Os dois agora passam
    pelos mesmos streams, e a abertura usa o mesmo `.fbsync-part` do motor — um filme cortado no
    meio nunca é entregue a outro app nem reenviado por cima do bom. Verificado no emulador:
    baixou, abriu no Chrome, foi alterado fora do app e voltou ao servidor (33 B conferidos pela
    API). O backup de fotos citado no achado original não existe mais
    (`docs/decisoes/remover-backup-de-fotos.md`). Sobra em memória só o download do APK de
    atualização (`AppsApi.download`, ~56 MB uma vez) — não é caminho de sincronização.
28. **[CORRIGIDO]** **`apps/apps/mobile/lib/src/session/session_provider.dart:59-63`** —
    `login()` marca sessão como logada antes de confirmar que `_credentialStore.save()` teve
    sucesso; falha silenciosa rara se o storage seguro falhar. Corrigido persistindo as
    credenciais ANTES de marcar a sessão logada, fechando o client e relançando em caso de falha.
29. **[CORRIGIDO]** **`apps/packages/lv_api_client/lib/src/auth_api.dart:62-64`** — comentário
    menciona um sinal `X-Renew-Token` que nenhum método deste cliente expõe ao chamador —
    investigação confirmou que o header é real (`server/http/auth.go`'s `withUser`) mas
    nunca era lido por nenhum client, deixando toda sessão expirar silenciosamente após 2h sem
    tentativa de renovação. Corrigido com `LvApiClient.onRenewNeeded`, ligado automaticamente por
    `AuthApi.login()`.
30. **`apps/packages/lv_sync_engine/lib/src/syncthing_local_engine.dart:100-112`** — `stop()` usa
    `ProcessSignal.sigint`, que o Windows ignora (força `TerminateProcess`) — sem encerramento
    gracioso do Syncthing local nesse SO. **Corrigido em 2026-10-26**: `stop()` pede o
    encerramento pela própria API REST local (`POST /rest/system/shutdown`) nos dois sistemas — a
    instância real fecha o banco e solta a trava do `--home` — e só no timeout recorre a
    `taskkill /T /F` (Windows) ou `pkill -P` (Linux). Era pior do que o achado dizia: no Windows o
    `kill` derrubaria apenas o **monitor**, deixando a instância filha viva com a trava e
    impedindo o próximo início. Teste de regressão real em
    `lv_sync_engine/test/syncthing_local_engine_test.dart` ("stop() leaves nothing holding the
    home directory: it starts again").
31. **[CORRIGIDO]** **`apps/packages/lv_sync_engine/lib/src/syncthing_local_engine.dart`** — TOCTOU
    clássico em `_findFreePort()`: a porta da API é pedida ao sistema e devolvida antes de o
    Syncthing bindar, então outro programa pode tomá-la nesse intervalo. **Corrigido em
    2026-11-11**, e era pior do que o achado dizia: o defeito grande não era a corrida, era que
    **ninguém olhava o `exitCode`**. Um bind falho no início é fatal no próprio Syncthing
    (`lib/syncthing/syncthing.go`, `apiSvc.WaitForStart()`), então o processo morria em ~1 s e o
    `_waitHealthy` ficava os 20 s inteiros batendo numa porta vazia para terminar culpando um
    timeout. Agora `_startOnce` anota a morte do processo (`_startupExited`), o `_waitHealthy`
    desiste na hora, e o `start()` tenta de novo com outra porta — até 3 vezes, **só** quando o
    processo morreu: um processo vivo e calado não falaria em outra porta, e três esperas de 20 s
    só atrasariam o erro. A "infraestrutura de teste para simular a corrida" acabou sendo um
    campo: `debugPortPicker` devolve uma porta que o teste está segurando
    ("start() comes back on another port when the chosen one is taken"). Sem a correção o teste
    falha em 25 s; com ela passa em 6 s, e o log mostra o Syncthing recusando a primeira
    (`Failed to start API/GUI … bind`) e subindo na segunda.
32. **[CORRIGIDO]** **`apps/packages/lv_api_client/lib/src/sync_events_client.dart:36-41`** — ao
    reconectar, o `_channel` antigo não era fechado explicitamente antes do novo (já morto pelo
    evento que disparou a reconexão, mas sem essa garantia explícita). Corrigido chamando
    `_channel?.sink.close()` no início de `_dial()`. Sem teste de regressão dedicado: a própria
    natureza do bug (nenhuma janela real de efeito observável, como o achado original já
    reconhecia) não permite um teste que discrimine honestamente "com" vs "sem" a correção.
33. **[CORRIGIDO]** **`server/frontend/src/components/prompts/NewSyncFolder.vue:9,19`** —
    labels de "Nome" e "Pasta no servidor" sem `for`/`id`, inconsistente com os campos de
    versionamento no mesmo formulário (que têm `for`/`id` corretos). Corrigido.
34. **[CORRIGIDO]** **`server/frontend/src/api/sync.ts`** — IDs interpolados em URL sem
    `encodeURIComponent`; sem risco prático hoje (IDs são gerados internamente), inconsistência
    defensiva. Corrigido envolvendo todo ID interpolado em `encodeURIComponent(...)`.
35. **[CORRIGIDO]** **`server/frontend/src/components/files/NewButton.vue:70-73`** —
    `menuPos` não soma `window.scrollX` (só soma `scrollY`); risco baixíssimo, a barra de topo não
    costuma ter overflow horizontal. Corrigido.

---

## Parte 2 — Sugestões visuais/UX

### Alta prioridade

- **Login web (`Login.vue` + `login.css`)** — nenhum campo tem `<label>` visível, só
  `placeholder` (falha WCAG 1.3.1, o placeholder some ao digitar). É a tela mais visitada do app
  pra isso faltar.
- **`SyncFolders.vue` (desktop) — botão "Sincronizar agora" por linha sem estado de carregamento**,
  ao contrário do botão "Sincronizar tudo" da toolbar (que já tem spinner). Numa pasta com muitos
  arquivos o usuário não sabe se o toque registrou.
- **Selo "Ativa" no mobile pode mascarar falha real** (ver achado #13 da Parte 1) — mesmo problema
  de UX visto do ângulo "parece bem quando não está".

### Média prioridade

- **Login web** — o link "criar conta"/"entrar" é um `<p @click>` sem `tabindex`/`role="button"`,
  inacessível por teclado.
- **`login.css` — card com `position: fixed`**, sem rolagem possível; em viewport muito baixo
  (celular em paisagem, ou variante com reCAPTCHA) o botão de submit pode ficar inalcançável.
- **`PasswordInput.vue` sem `label`/`aria-label` consistente** em `Login.vue` (2×),
  `components/prompts/Share.vue`, `DetailsPanel.vue` — enquanto `UserForm.vue` e as telas de
  sincronização já fazem certo (`label for` + `id`). Vale padronizar.
- **`SyncDevices.vue` sem canal ao vivo** — ao contrário de `SyncFolders.vue` (WebSocket), a lista
  de dispositivos pareados não atualiza sozinha quando um pareamento acontece do outro lado (app
  desktop/mobile); usuário precisa dar F5.
- **Desktop: campo de senha do login sem mostrar/ocultar** — o reskin web deu esse tratamento a 7
  pontos diferentes; o desktop Flutter ficou de fora, inconsistência entre plataformas.
- **Desktop: breadcrumb de arquivos não clicável por segmento** — a referência ownCloud/Nextcloud
  Desktop permite pular direto pra qualquer pasta ancestral clicando nela.

### Baixa prioridade

- `DetailsPanel.vue`: abas "Detalhes"/"Compartilhar" sem `role="tablist"`/`aria-selected`.
- `SyncFolderVersions.vue` (web): tamanho de versão em bytes crus, sem formatação humana (KB/MB) —
  inconsistente com o resto do app.
- Mensagens de erro/logout do login web sem `role="alert"` (não anunciadas por leitor de tela).
- `LeviaAppBar` (desktop): ícone de nuvem repetido em sub-telas ("Conflitos · X") é ruído visual
  sem agregar informação — considerar omitir fora da tela inicial.
- Ícones decorativos (nuvem, pasta aberta, selo de status) sem `Semantics` explícita nos dois apps
  Flutter — baixo impacto onde já há texto ao lado, mas vale revisar numa auditoria dedicada.
- Ausência de `autofillHints` nos campos de login do app desktop (gerenciador de senha do SO não
  oferece salvar/preencher).
- Nenhum ícone por tipo de arquivo no navegador de arquivos do desktop (todo arquivo usa o mesmo
  ícone genérico) — é a lacuna mais visível comparada à referência real.

---

## Parte 3 — Roteiro de testes manuais

```
[Funcionalidade: Pareamento de dispositivo — corrida em código único]
Pré-condição: usuário logado, código de pareamento emitido.
1. Disparar duas requisições POST /api/sync/devices/pair com o MESMO código e deviceId
   diferentes, o mais simultâneas possível → Resultado esperado: a segunda falha (código já
   usado). Sob o bug #1: risco real de as duas terem sucesso.

[Funcionalidade: Pareamento de dispositivo — corrida no compartilhamento de pasta]
Pré-condição: usuário com 1 pasta sincronizada já criada.
1. Emitir dois códigos distintos, um pro "Dispositivo A" e outro pro "Dispositivo B".
2. Disparar os dois PairDevice quase simultaneamente.
3. Consultar a config real da pasta no Syncthing (GET /rest/config/folders/{id}, via socket
   unix) → Resultado esperado: os dois dispositivos aparecem em `devices`. Sob o bug #2: só um
   aparece.

[Funcionalidade: Cota — uploads concorrentes perto do limite]
Pré-condição: usuário com quotaBytes=1000, 900 já usados.
1. Disparar 5 uploads concorrentes de 100 bytes cada (deveria caber só 1) → Resultado esperado:
   só 1 aceito, 4 rejeitados. Sob o bug #6: vários podem passar simultaneamente.

[Funcionalidade: Criar pasta sincronizada — botão "Criar" (desktop)]
Pré-condição: logado, tela de Sincronização aberta.
1. Clique em "Nova pasta sincronizada" → escolha uma pasta local.
2. Digite nome e pasta no servidor, SEM tocar no dropdown "Modo" → Resultado esperado: botão
   "Criar" habilita. Sob o bug #3: continua desabilitado.
3. Só então clique no dropdown (mesmo sem trocar o valor) → botão habilita (confirma a causa).

[Funcionalidade: Troca de servidor (desktop)]
Pré-condição: nenhuma.
1. Logue no servidor A, abra Sincronização (pareia automaticamente), crie uma pasta.
2. Saia (logout).
3. Logue num servidor B diferente, abra Sincronização, crie uma pasta.
4. Espere ~1min → Resultado esperado: a pasta sincroniza de verdade com B. Sob o bug #4: fica
   "sincronizando" pra sempre, sem erro visível.

[Funcionalidade: Ações destrutivas sem confirmação (desktop)]
1. Numa pasta com conflito real, clique "Descartar" → hoje apaga na hora, sem confirmação.
2. Numa pasta com versão antiga, clique "Restaurar" → hoje sobrescreve sem confirmação.

[Funcionalidade: Login — erro de rede (web)]
1. Desligue a rede e tente logar → hoje nenhuma mensagem aparece (bug #8).
2. Navegue só com Tab/Enter, sem mouse → hoje não dá pra alternar "criar conta"/"entrar".
3. Redimensione a janela pra ~400px de altura com reCAPTCHA habilitado → confirmar se o botão
   Entrar fica alcançável.

[Funcionalidade: Pareamento de dispositivo — reflexo ao vivo (web)]
1. Abra "Parear dispositivo" no navegador A, copie o código.
2. No app desktop/mobile, insira o código e confirme.
3. Sem fechar/reabrir nada no navegador A, veja a lista de dispositivos → hoje NÃO atualiza
   sozinha, precisa de F5.

[Funcionalidade: Sincronização em segundo plano (mobile)]
Pré-condição: pasta sincronizada e ligada a uma pasta local.
1. Force-stop do app → a tarefa periódica do WorkManager ainda deve disparar em ~15min e
   sincronizar sem o app aberto.
2. Matar o processo durante uma sincronização grande (50+ arquivos) em andamento → reabrir e
   sincronizar de novo não deve duplicar nem corromper arquivos.
3. Limpar dados do app (perde `sync_state.json`) mantendo a pasta local intacta → próxima
   sincronização não deve apagar nada no servidor (bug #11: estado zerado deveria virar
   "primeira sincronização", não "apagaram tudo localmente").

[Funcionalidade: Auto-upload de fotos (mobile)]
1. Tirar uma foto nova → deve aparecer no servidor numa passada de sync.
2. Negar a permissão de fotos → aviso claro, sem crash.
3. Revogar a permissão depois de concedida e forçar sync manual → deve voltar a pedir, não
   travar silenciosamente.

[Funcionalidade: Sidecar do Syncthing — falha persistente]
Pré-condição: backend com --syncthingBinary apontando pra um binário que sempre falha.
1. Deixar falhar mais de 8 vezes seguidas → GET /api/sync/engine/status deve reportar
   state="erro" e parar de tentar reiniciar sozinho.

[Funcionalidade: Fechar app no Windows (desktop)]
Pré-condição: build Windows rodando, Sincronização já ativa.
1. Feche a janela pelo "X" (não pelo botão Sair) → processo do Syncthing local deve terminar
   (bug #24 — verificar no Gerenciador de Tarefas).

[Funcionalidade: Botão "New"/menu de contexto (web) — regressão]
1. Clique no botão "New" 5 vezes seguidas rapidamente → abre/fecha a cada clique, nunca trava.
2. Clique em "New", depois fora do menu → fecha normalmente.
```

---

## Parte 4 — Sugestões de recursos e melhorias

### Melhorias incrementais

1. **Confirmação antes de "Descartar"/"Restaurar" no desktop** (mesma UX já usada em "Parar de
   sincronizar") — reduz risco real de perda de dado por clique acidental.
2. **Indicador de carregamento no "Sincronizar agora" por pasta (desktop)**, mesmo padrão já usado
   no "Sincronizar tudo".
3. **Expor `maxConflicts`/`ignoreDelete`/`versionsToKeep` nos apps Flutter** — já existem no
   backend e na web (`sync/models.go`, `frontend/src/types/sync.d.ts`), mas os dois apps ainda só
   permitem ajustar essas configurações pela web.
4. **Botão de mostrar/ocultar senha no login desktop**, espelhando `PasswordInput.vue` da web.
5. **Padronizar `label for`/`id` em todo uso de `PasswordInput.vue`** (web) — hoje inconsistente
   entre telas.
6. **Persistir e exibir o resultado da última sincronização por pasta (mobile)** — sucesso/erro +
   timestamp, resolvendo o achado do selo "Ativa" enganoso.
7. **Paralelizar `EnsureFolderSyncSettings`** (catch-up de startup) do mesmo jeito que `PairDevice`
   foi paralelizado nesta sessão — hoje sequencial por pasta, com timeout fixo de 30s total.
8. **Auto-upload de vídeos além de fotos (mobile)** — `PhotoSyncEngine` hoje só pede
   `RequestType.image`; DCIM/Camera tipicamente mistura os dois, mesmo fluxo de permissão já
   implementado serviria.
9. **Breadcrumb clicável por segmento no navegador de arquivos do desktop.**

### Recursos novos

1. **`PairDevice.vue` (web) fazer polling do status do pareamento** enquanto o diálogo está
   aberto, fechando/avisando sozinho quando o dispositivo aparecer pareado do outro lado — evita o
   usuário ficar sem saber se deu certo.
2. **Estender o WebSocket de eventos pra dispositivos conectados/pareados** (web) — hoje só cobre
   pastas; unificaria a experiência "tudo em tempo real" que já existe pro resto da sincronização.
3. **Notificação Android quando a sincronização em background falhar repetidamente** — hoje o único
   rastro é `adb logcat`, inacessível ao usuário final.
4. **Indicador de "última sincronização há Xmin/h" na lista de pastas (mobile)**, aproveitando o
   timestamp sugerido na melhoria incremental #6.
5. **Endpoint/mecanismo pra listar "dispositivos órfãos"** no backend — compartilhados no Syncthing
   real mas sem `DeviceLink` correspondente no storage, consequência direta do achado #5 da Parte
   1; daria uma trilha de recuperação pra esse estado inconsistente já possível hoje.
6. **Ícones por tipo de arquivo (ou preview de thumbnail) no navegador de arquivos do desktop.**
7. **Indicador de progresso de sincronização por pasta (% ou bytes)** no desktop — o evento
   `StateChanged` já chega em tempo real, dá pra expandir a granularidade sem nova infraestrutura.

---

## Parte 5 — Documentação de padrões do projeto

`docs/PADROES_DO_PROJETO.md` (raiz do repositório) foi **atualizado** — já existia de uma rodada
anterior (fase de fundação), mas descrevia uma biblioteca de componentes (`.lv-cartao`, `LvCard`,
`LvBadge`, `LvModeChip`) que nunca chegou a ser construída dessa forma; o reskin real que emergiu
ao longo do projeto foi mais simples (web: retintar variáveis CSS já existentes do filebrowser;
Flutter: widgets pequenos e diretos como `LeviaAppBar`/`SyncFolderIcon` sobre Material puro, sem
biblioteca própria). O arquivo foi reescrito pra refletir o que existe de fato, mais os padrões de
código levantados nesta auditoria (isolamento por `OwnerUserID`, ponto único de tradução pro
Syncthing, convenção de redação de Device ID, normalização "≤0 só na criação", sistema de prompts
do frontend, convenção de teste contra sistemas reais). Este projeto tem o kit de padrões genérico
presente (`docs/padroes-base/`) e um `CLAUDE.md` próprio com decisões já registradas — o
`docs/PADROES_DO_PROJETO.md` só documenta as decisões concretas deste projeto, sem duplicar as regras
universais do kit.

---

## Resumo final

- **Arquivos analisados**: 75 (16 Go + 26 Vue/TS + 16 Flutter desktop + 19 Flutter mobile + 17
  pacotes/design — alguns arquivos de config contam à parte).
- **Problemas por severidade**: 0 crítico, 4 alto (**corrigidos**), 11 médio (**corrigidos**), 20
  baixo (15 corrigidos, 5 adiados deliberadamente com motivo registrado) — 35 no total, 30
  corrigidos.
- **Sugestões visuais por prioridade**: 3 alta, 6 média, 7 baixa — 16 no total.
- **Funcionalidades cobertas pelo roteiro de testes**: 13.
- **Sugestões de recursos/melhorias**: 9 incrementais + 7 novas — 16 no total.
- **`docs/PADROES_DO_PROJETO.md`**: atualizado (existia, estava desatualizado/aspiracional em partes).
- **Kit de padrões**: presente (`docs/padroes-base/`) — revisão avaliou conformidade com as
  invariantes já documentadas no `CLAUDE.md` do projeto, além de consistência interna geral.
- **Correção dos 4 altos**: #1 e #2 (corridas de concorrência) ganharam teste de regressão
  determinístico (falha de verdade sem o fix, passa com `-race` com ele — reproduzido ao vivo, não
  só análise estática). #3 (botão "Criar") corrigido nos dois apps. #4 (troca de servidor) corrigido
  e testado no nível da função pura (`homeDirSuffixForServer`); o cenário completo com dois
  servidores reais distintos não foi reproduzido ao vivo nesta rodada — ver roteiro de testes acima.
- **Correção dos 11 médios**: todos com teste de regressão que falha sem o fix e passa com ele,
  reproduzido de verdade contra o container Docker/Syncthing real onde fazia sentido (#5, #15 —
  nome de arquivo com `#`/`?` virava outro arquivo de verdade, confirmado) ou no nível da função
  pura onde bastava (#14, cálculo de contraste). De brinde, dois testes de integração próprios
  (`sync_coordinator_test.dart` do desktop e `integration_test.dart` do `lv_api_client`) foram
  corrigidos por deixarem pasta órfã no backend compartilhado a cada rodada — achado no processo de
  validar os fixes, não no escopo original da auditoria.
- **Correção dos 15 baixos**: mesmo padrão de teste de regressão dos altos/médios, exceto #32 (ver
  o próprio item — natureza não testável de forma discriminante). Achado adicional no processo:
  investigar #29 (comentário sobre `X-Renew-Token`) revelou que o header é real e o backend sempre
  o envia, mas nenhum app jamais o lia — toda sessão expirava silenciosamente após 2h sem qualquer
  tentativa de renovação; virou uma correção funcional real (`LvApiClient.onRenewNeeded`), não só
  um ajuste de comentário.
- **#24 e #30 saíram desta lista em 2026-10-26**, quando passou a existir uma máquina Windows:
  os dois foram corrigidos e validados lá (ver cada item e `docs/decisoes/app-windows.md`).
  Não resta nenhum adiado (ver o item seguinte).
- **Adiados deliberadamente (eram 5 baixos, hoje nenhum)**: os dois últimos saíram em
  2026-11-11. **#31**: a mitigação não era desproporcional — o retry são seis linhas e a
  "infraestrutura para simular a corrida" é um campo que o teste substitui. **#27**: metade já
  tinha sido feita junto com o motor de sincronização, e a outra metade eram duas chamadas.
  Ver cada item.
  **#25 saiu desta lista em 2026-10-28**: a cobertura de teste de widget do desktop não exigia o
  refactor de injeção de dependência que se supunha — ver a Reconciliação no começo deste arquivo.
- `sync/service_test.go` (744 linhas) foi conferido por cobertura funcional, não
  auditado assert-por-assert. `photo_sync_engine.dart` (mobile) não tem teste automatizado (já uma
  limitação conhecida, depende de MediaStore real) — a leitura do fluxo de permissões ali é só
  análise estática.
