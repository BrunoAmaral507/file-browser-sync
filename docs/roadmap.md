# Roadmap

Fases 0–1 podem rodar em paralelo (backend e frontend não dependem um do outro ainda). Fase 2 é o
primeiro ponto de sincronização real entre os dois lados.

| Fase | Escopo | Critério de aceite |
|---|---|---|
| **0 — Fundação** | `server/` e `third_party/syncthing/` no repositório (submodules no início; cópias independentes desde 2026-10-27); compilar Syncthing a partir da fonte (`scripts/build-syncthing.sh`); auditoria de segurança básica corrigida (rate limit, cookies, headers); `tokens.json` + geração CSS/Dart; docs vivas criadas; nome definitivo do produto: **"File Browser Sync"** (decidido 2026-10-09, ver `CLAUDE.md`) | Login/upload/download/preview 100% funcionando herdado; build do Syncthing a partir da fonte funcionando; paleta aprovada nos dois temas |
| **1 — Web reestilizado + sidecar isolado** | ✅ `syncthingmgr` sobe o processo Syncthing com healthcheck/restart; módulo `quota/` com bloqueio de upload acima do limite; paleta aplicada; entrada "Sincronização" na sidebar (lista plana, mesmo padrão do Nextcloud trazido como referência); botão "New" de destaque no topo da listagem de arquivos (dropdown pasta/arquivo/upload), sidebar agora só navegação; lista contínua sem separador Folders/Files e menu "..." por linha no modo list; painel de detalhes lateral (metadados + compartilhamento de verdade, sem Atividades/Versões fictícias); tela de login com card destacado; componente `PasswordInput.vue` (mostrar/ocultar senha) aplicado em login, troca de senha, criar usuário, reautenticação, os dois fluxos de compartilhamento e a página pública de compartilhamento (7 pontos no total); Preview/Editor de arquivo e a página pública em si já comparados com o Nextcloud, sem gap visual relevante encontrado além do toggle de senha; aviso de upstream arquivado reescrito pro contexto do fork (era o texto genérico do File Browser original, sem tradução pt-br nenhuma). Todas as telas web planejadas para este passo do reskin foram cobertas. ✅ Visual do app desktop reskinado estilo ownCloud/Nextcloud Desktop (Fase 3 — status). ✅ Visual do app mobile reskinado estilo ownCloud/Nextcloud Android (Fase 4 — status). | ✅ Backend sobrevive a `kill -9` no Syncthing; upload bloqueado ao ultrapassar cota; sidebar navega pra sincronização; botão "New" cria pasta/arquivo/upload de verdade; menu "..." por linha apaga de verdade; painel de detalhes cria/lista/apaga share de verdade; login real funciona com o card novo; toggle de senha funciona nos 7 pontos onde foi aplicado, incluindo a página pública; aviso de upstream traduzido e correto nos dois idiomas. |
| **2 — Domínio de sincronização end-to-end** | ✅ Backend completo: `SyncFolder`/`DeviceLink`/`PairingToken` + endpoints `/api/sync/*` (pastas, dispositivos, pareamento, conflitos, versões, eventos, status/restart do engine), validados com processos reais do Syncthing. ✅ Telas web completas: pastas (listar/criar/pausar/apagar, status ao vivo via WebSocket), dispositivos (listar/revogar/parear), conflitos (listar/resolver) e versões (listar/restaurar). | ✅ Pasta criada via API registra e sincroniza; pareamento de dispositivo funciona; conflito real resolvido via API (confirmado no filesystem); versão antiga restaurada via API (confirmado no filesystem); tudo com UI web de ponta a ponta. |

**Nota de escopo (atualizada após a UI web da Fase 2 ficar completa)**: histórico de versões (`GET/POST .../versions[/restore]`) e WebSocket de eventos (`GET /api/sync/events`) foram implementados na Fase 5; a UI web (`SyncFolders.vue`, dispositivos/pareamento, conflitos, versões) foi implementada depois, com o Nextcloud local como referência visual — ver seção "Fase 2 — status" abaixo para o detalhamento e a revisão de código que seguiu. Manifesto de upload mobile (`GET /api/sync/mobile/manifest`) segue não implementado — o app mobile real (Fase 4) acabou usando `PollingSyncEngine` via `/api/resources` direto, sem precisar desse endpoint; hoje é escopo morto, não uma pendência.

## Fase 3 — status (app Desktop Flutter)

- [x] Workspace Dart nativo criado (`apps/`, sem Melos — ver `docs/decisoes/apps-flutter.md`).
- [x] `lv_ui`: pacote com o tema gerado da paleta aprovada.
- [x] `lv_api_client`: cliente HTTP completo (auth, arquivos, sincronização), testado com testes de
      unidade e um teste de integração real contra o container Docker local (login, listar
      arquivos, criar/listar/deletar pasta sincronizada, status do engine — tudo passou contra o
      backend de verdade).
- [x] `apps/desktop`: MVP de leitura — login (endereço de servidor + credenciais) e navegador de
      arquivos somente leitura. **Testado pelo usuário de verdade** (rodou o app na própria tela,
      fez login contra o container Docker local, viu a listagem de pastas). Um bug real só
      apareceu nesse teste (não pego por `flutter analyze`): `setState(() => _future = ...)` com
      corpo em seta retorna implicitamente o `Future` da atribuição, que o Flutter rejeita em
      runtime — corrigido.
- [x] **Reskin visual estilo ownCloud/Nextcloud Desktop** nas 5 telas (login, arquivos,
      sincronização, conflitos, versões): `LeviaAppBar` (barra superior com cor de marca sólida,
      igual ao topo do ownCloud Desktop, em vez do `AppBar` branco padrão) e
      `SyncFolderIcon`/`SyncStatusVisual` (ícone de pasta com selo de status colorido sobreposto —
      verde "em dia", laranja "pausada"/"sincronizando", vermelho "erro" — em vez de um ícone
      neutro fixo), tela de login redesenhada como o assistente de conexão do ownCloud/Nextcloud
      (bloco de marca sólido no topo do card). Cores 100% de `LvTokens`
      (`design/tokens/tokens.json`), nada inventado. Escopo contido a `apps/desktop/` — `lv_ui`
      (tema compartilhado com o mobile) não foi tocado, pra não mudar o app mobile de brinde; o
      reskin do mobile segue em aberto. **Tentativa de referência visual ao vivo bloqueada**:
      instalado o Nextcloud Desktop Client via Flatpak pra servir de referência, mas capturar
      screenshot da janela nativa não funcionou neste ambiente Wayland (sem portal de screenshot
      configurado, ferramentas X11 disponíveis — `import`, `xwininfo` — não enxergam janelas
      Wayland nativas, incluindo as do próprio app Flutter Linux rodado localmente pra teste) —
      reskin feito a partir do padrão visual conhecido do ownCloud/Nextcloud Desktop, não
      comparação pixel a pixel; Flatpak desinstalado depois de confirmado o bloqueio. Validado:
      `flutter analyze` limpo, `flutter test` (unitários + os 5 testes de integração real com
      `--run-skipped`, contra o container Docker e o binário do Syncthing real) passando, `flutter
      run -d linux --release` sobe sem erro de renderização (só a tela de login foi alcançável sem
      automação gráfica, dado o bloqueio de screenshot).
- [x] `SyncthingLocalEngine` real rodando no desktop, pareamento automático (sem passo manual —
      acontece sozinho na primeira vez que a tela de Sincronização abre, já que quem está logado
      já está autenticado), criação de pasta sincronizada (escolhe pasta local via `file_picker`,
      cria no servidor e registra no Syncthing local na mesma ação), e o CRUD completo:
      pausar/retomar e parar de sincronizar (com confirmação), além de listar. Testado de ponta a
      ponta contra o container Docker real.
- [x] Ciclo de vida do subprocesso do Syncthing local corrigido: fechar o app de qualquer jeito
      que não seja o botão de logout (fechar a janela, Ctrl+C) deixava o processo do Syncthing
      órfão rodando pra sempre em segundo plano. Corrigido com handler de SIGINT/SIGTERM que
      desliga o `SyncCoordinator` antes de sair — validado com teste de integração real (processo
      efetivamente termina, não só "achamos que sim").
- [ ] Escopo confirmado com o usuário: o app desktop/mobile é só login + sincronização de
      pastas/arquivos — gestão de conta/usuários/configurações fica exclusivamente na web.
- [x] **Suporte Windows feito e testado numa máquina Windows 11 real (2026-10-26)**: plataforma
      `windows/` criada, runner Win32 com o mesmo contrato do GTK (instância única, `--background`,
      `--quit`, duplo clique em marcador, fim de sessão do Windows no lugar do SIGTERM), autostart
      no registro, toast WinRT, bandeja pelo mesmo `tray_manager`, e instalador `.exe` por usuário
      com atualização silenciosa. Ver `docs/decisoes/app-windows.md`. Validado: 126 testes do
      desktop + 8 do `lv_sync_engine` (Syncthing real) + os 3 de integração do `SyncCoordinator`
      contra o servidor local, e as mecânicas do runner conferidas com o binário de release
      (abrir, abrir de novo → mesma janela, `--background` sem janela, `--quit` encerrando app e
      Syncthing, `--quit` sem app aberto não subindo nada) e com o app instalado pelos atalhos do
      Menu Iniciar.
- [x] **Bug real achado rodando o app de verdade (2026-09-04)**: `flutter run -d linux` (pedido
      explícito do usuário — "execute o app desktop") expôs no console uma exceção repetida do
      próprio framework Flutter: *"ListTile background color or ink splashes may be invisible"*.
      Causa: `ContentPanel` (`widgets/content_panel.dart`, o painel arredondado que envolve o
      conteúdo de toda tela) pinta seu próprio fundo (`colorScheme.surface`) num `Container` — esse
      `DecoratedBox` fica entre qualquer `ListTile`/`InkWell` descendente e o `Material` raiz
      distante do `Scaffold`, escondendo o splash de toque. Afeta toda tela que lista `ListTile`
      dentro de `ContentPanel`: listagem de arquivos, atividade, conflitos e versões de
      sincronização — reproduzido logo na tela inicial, sem nenhuma navegação. Corrigido envolvendo
      o `child` do `ContentPanel` num `Material(type: MaterialType.transparency)` — dá aos
      descendentes uma superfície de pintura própria, sem mudar nada visualmente. Regressão coberta
      por `test/content_panel_test.dart` (widget test novo, primeiro do projeto a usar
      `testWidgets`/`pumpWidget` — os demais são só testes de lógica pura), confirmada com
      `git stash` que falha sem o fix e passa com ele; app relançado do zero depois do fix, log sem
      nenhuma exceção.
- [x] **"Lembrar login" no desktop (2026-09-04)**: pedido do usuário depois de perceber que tinha
      que logar de novo a cada execução — não era decisão de produto, era lacuna mesmo (o app
      mobile já tinha a peça técnica pronta, `CredentialStore`, mas só pra logar sozinho em segundo
      plano, nunca pra restaurar a sessão da tela de login). `TokenStore` (novo,
      `session/token_store.dart`, `flutter_secure_storage`) persiste `serverUrl`/`username`/token
      (JWT, não usuário/senha — o app só precisa de sessão em primeiro plano, diferente do mobile)
      no login, e `SessionNotifier.restore()` (chamado uma vez em `main()`) tenta retomar: carrega o
      token salvo, chama `/api/renew` pra validar E já girar pra um token fresco; se falhar (token
      expirado/revogado), limpa o que estava salvo e cai na tela de login normal. `LoginScreen`
      mostra um spinner simples enquanto isso (`SessionState.isRestoring`) em vez de piscar o
      formulário antes de redirecionar. Renovações automáticas em segundo plano
      (`LvApiClient.onRenewNeeded`) também atualizam o token persistido, pra uma sessão longa não
      ficar guardando um token cada vez mais velho. `homeDir` do Syncthing local passou a usar
      `client.baseUrl` (resolvido, com esquema) em vez do texto cru digitado pelo usuário — mesmo
      valor que `restore()` tem disponível, senão uma sessão restaurada cairia num `homeDir`
      diferente do login original e pareceria "despareada".
      **Achado durante a implementação**: `flutter_secure_storage` no Linux precisa do pacote de
      sistema `libsecret-1-dev` (instalado manualmente pelo usuário, não vem por padrão) — sem ele
      o build nem gera (`CMake Error ... libsecret-1>=0.18.4`). **Bug real pego rodando de
      verdade**: `restore()` sendo chamado em `main()` antes de `runApp()` derrubava o app na
      inicialização (`Binding has not yet been initialized` — `flutter_secure_storage` precisa do
      binding de plugins, que só existe depois de `WidgetsFlutterBinding.ensureInitialized()`/
      `runApp()`); corrigido chamando `ensureInitialized()` explicitamente antes (idempotente).
      Coberto por 5 testes de integração novos em `test/session_provider_test.dart` (login persiste
      e um notifier novo com o mesmo store restaura sem senha; restore() é no-op sem nada salvo;
      token inválido salvo é limpo em vez de ficar tentando de novo; logout limpa o que foi salvo;
      persistência falhando faz login falhar alto em vez de deixar a sessão "logada" com o
      "lembrar" quebrado — mesma classe de bug já achada e corrigida uma vez no `CredentialStore` do
      mobile) — os 2 testes já existentes desse arquivo precisaram passar a injetar um
      `_FakeTokenStore` em memória, já que `flutter_secure_storage` não tem implementação nenhuma
      registrada num `flutter test` puro (mesma razão pela qual o mobile já fazia isso com o
      `CredentialStore`). `flutter analyze`/`flutter test` limpos; app relançado do zero após cada
      correção, log sem exceções.
- [x] **"Aguardando" preso em pastas já sincronizadas (2026-09-04)**: usuário notou que o status às
      vezes fica em "Aguardando" por um tempo mesmo com tudo já sincronizado. Investigação achou
      duas causas reais e independentes do lado do Syncthing (limite de pastas escaneando/
      sincronizando ao mesmo tempo — `MaxFolderConcurrency`, default = núcleos de CPU — e o
      reescaneamento periódico incondicional, `RescanIntervalS`, default 3600s, mesmo com FSWatcher
      ligado) mas a causa mais provável era um bug nosso: `sync_status_icon.dart`'s
      `SyncStatusVisual` só sabia o estado de uma pasta através de eventos `StateChanged` ao vivo —
      nunca perguntava "qual é o estado agora?" ao abrir a tela. Como o Syncthing só emite esse
      evento numa transição de estado (nunca como retrato do estado atual), uma pasta que já estava
      `idle` antes de abrir a tela (ou antes da última reconexão do WebSocket) nunca gerava evento
      nenhum, e a UI caía num rótulo genérico de "desconhecido" (`sync_status_icon.dart`'s `default`)
      até a próxima mudança real de estado — podendo ser a próxima hora, no reescaneamento
      periódico.
      Corrigido com um endpoint novo, ponta a ponta: `GET /api/sync/folders/{id}/status` (backend,
      `sync/stclient.go` `folderStatus` → `GET /rest/db/status?folder=X` do próprio Syncthing,
      `sync/service.go` `Service.FolderStatus` faz a checagem de posse) → `SyncApi.folderStatus()`
      (`lv_api_client`, compartilhado com o mobile) → `SyncFoldersScreen._seedLiveState()` (desktop),
      chamado a cada `_reload()` (abertura da tela e botão de atualizar) só para pastas que ainda
      não têm um estado ao vivo conhecido — não pisa em cima de um estado já populado por evento
      real. **Limitação residual, documentada, não corrigida agora**: uma reconexão do WebSocket
      *depois* da tela já aberta não dispara um novo fetch — só a abertura inicial/refresh manual
      busca o estado atual; se a lacuna reaparecer especificamente após uma queda de conexão, esse é
      o próximo ponto a cobrir.
      Testado com um teste de integração real em cada camada (Go, `TestFolderStatusReturnsARealSyncthingState`,
      contra o binário real do Syncthing; Dart, `folderStatus returns a real Syncthing state...` em
      `lv_api_client`, contra o Docker local) — ambos confirmados falhando na compilação sem o
      método novo (feature nova, não existia antes). `go build`/`go vet`/`go test` e
      `flutter analyze`/`flutter test` limpos; app relançado do zero, log sem exceções.
- [x] **Erros visíveis, navegação unificada e árvore de ignorados (2026-09-04)**: pedido único do
      usuário reunindo 5 queixas de UX de sincronização no desktop. Plano completo aprovado antes de
      implementar (Plan Mode); as 4 seções abaixo cobrem os 5 itens.
      1. **Erros de sincronização visíveis**: duas pastas mostravam status "Erro" mas a Atividade não
         mostrava nada — mesma causa raiz da lacuna do "Aguardando" (evento `StateChanged` só carrega
         o motivo do erro no campo `error`, que ninguém lia; o evento dedicado `FolderErrors`
         — `{folder, errors: [{path, error}]}`, um por arquivo — nem era reconhecido, caía no
         `default` e era descartado). Novo endpoint ponta a ponta `GET /api/sync/folders/{id}/errors`
         (backend: `sync/stclient.go` `folderErrors` → `GET /rest/folder/errors` do Syncthing;
         `sync/service.go` `Service.FolderErrors`; `lv_api_client`: `LvFileError`/`SyncApi.folderErrors`).
         `sync_event_description.dart` renomeado `describeSyncEvent` → `describeSyncEvents` (retorna
         `List<SyncEventDescription>`, nunca mais `null` — rename forçou erro de compilação em vez de
         um bug silencioso nos call sites); `StateChanged` agora lê `event.data['error']`; novo case
         `FolderErrors` expande em uma entrada por arquivo. `activity_screen.dart` e
         `sync_error_notifications.dart` (agrupa múltiplos erros do mesmo evento numa notificação só)
         atualizados. Nova tela `sync_errors_screen.dart` (diagnóstico, sem ação de resolver, mesmo
         esqueleto de `sync_conflicts_screen.dart`) em `/sincronizacao/erros`. Como o usuário relatou
         não ter achado a informação em lugar nenhum, o `_FolderCard` ganhou um link "Ver detalhes do
         erro" sempre visível no corpo do card quando em erro — não só mais um item no menu "...".
      2. **Ícone "Aguardando" cinza destoava da paleta**: pasta recém-criada (sem evento ainda) usava
         `Icons.check_circle_outline` cinza — lido como "sucesso" na cor errada. `SyncStatusVisual`
         ganhou `bool loading` (true só no case `default`); `SyncFolderIcon` renderiza um
         `CircularProgressIndicator` pequeno no lugar do ícone estático nesse caso — genuinamente
         curto graças ao `_seedLiveState` já existente.
      3. **Aba "Arquivos" removida** (decisão confirmada com o usuário, não só um atalho a mais): app
         fica com 3 abas (Sincronização/Atividade/Conta, reindexadas em `app_shell.dart`); redirect
         pós-login passa a ser `/sincronizacao`. `file_browser_screen.dart` renomeado
         `sync_folder_browser_screen.dart` (confirmado por grep: usado só pela rota removida — o
         arquivo homônimo do app mobile é outro pacote, não afetado) e passou a exigir
         `required LvSyncFolder folder` em vez de navegar a partir de `/`. `_FolderCard` do
         `sync_folders_screen.dart` virou clicável (`Material`+`InkWell` no lugar do `Container` puro)
         abrindo `/sincronizacao/pasta`.
      4. **Árvore de itens ignorados, somente leitura** (decisão confirmada: sem checkbox, itens
         ignorados em cor mais fraca): novo pacote `sync/ignoremask.go` reimplementando o suficiente
         da semântica `.stignore` do Syncthing (`/` inicial = só raiz; sem `/` = qualquer profundidade,
         via `{**/,}padrão` — um `**/padrão` sozinho não bate na própria raiz, já que exige uma `/`
         literal depois; `!` nega; último padrão que bate vence) usando `github.com/gobwas/glob`
         (dependência nova, não um pacote interno do Syncthing — não viola a regra de nunca importar
         `third_party/syncthing/lib/*`; **atenção**: a v1.0.0 publicada mudou a API de uma interface `Glob` para
         `*glob.Pattern`, diferente da API mais antiga documentada por aí). Novo `sync/ignoretree.go`:
         `Service.FolderTree` varre o filesystem real (`os`/`filepath` puro, nunca `afero` — convenção
         já valia em todo `sync/`) e monta uma árvore JSON aninhada com `ignored` propagado
         recursivamente pros filhos de um diretório ignorado (sem reavaliar padrões filho a filho —
         mesmo efeito de o Syncthing nunca escanear abaixo de um diretório excluído). Deliberadamente
         **não** construído em cima de `GET /rest/db/browse` (a própria API de árvore do Syncthing):
         ele usa o índice global e **esconde** itens já ignorados em vez de mostrá-los — o oposto do
         que essa visão precisa. Novo endpoint `GET /api/sync/folders/{id}/tree`; `lv_api_client`:
         `LvSyncTreeNode` (recursivo) + `SyncApi.folderTree`. Nova tela `sync_folder_tree_screen.dart`
         (`ExpansionTile` por diretório, cor esmaecida + ícone de "olho cortado" por nó ignorado, sem
         nenhum `onTap`/checkbox), alcançada pelo novo item de menu "Ver estrutura completa" em
         `/sincronizacao/arvore`. O editor de padrões em texto livre (`_IgnorePatternsDialog`)
         continua existindo sem mudanças — a árvore é um complemento de visualização, não substitui.

      Testado em toda camada: Go (`sync/ignoremask_test.go` unitário puro — padrão simples/só-raiz/
      implícito/negação/último-vence/comentários; `sync/ignoretree_test.go` unitário puro com
      `t.TempDir()` — marca arquivos batendo padrão, propaga ignorado pros filhos, pula
      `.stfolder`/`.stversions`; `sync/ignoretree_integration_test.go` e
      `TestFolderErrorsReturnsEmptyListForAHealthyFolder` em `service_test.go`, ambos contra o binário
      real do Syncthing, cobrindo isolamento entre usuários e o cruzamento árvore+padrões de verdade);
      `lv_api_client` (`folderErrors`/`folderTree`, testes de integração reais contra o Docker
      reconstruído); `sync_event_description_test.dart` (casos novos pra `StateChanged` com `error` e
      `FolderErrors` com múltiplos arquivos). `go build`/`go vet`/`go test` e
      `flutter analyze`/`flutter test` limpos; app relançado do zero após as mudanças, log sem
      exceções.
      **Achado à parte, fora do escopo desta mudança**: o disco deste ambiente de desenvolvimento
      está com só ~1,9 GB livres de 207 GB (100% de uso) — isso é o que estava causando o erro real
      que o usuário via nas duas pastas ("insufficient space on disk for database", no índice interno
      do Syncthing LOCAL do próprio desktop, não relacionado ao endpoint novo de erros do servidor).
      Vale liberar espaço em disco separadamente.
- [x] **Crash real `setState() callback argument returned a Future` + navegação do desktop
      redesenhada (2026-09-04)**: uso real da rodada anterior gerou 3 achados.
      1. **Crash confirmado por screenshot real do usuário** (`_SyncErrorsScreenState`, tela
         vermelha do Flutter) ao abrir a tela de erros de sincronização recém-criada. Causa raiz:
         `setState(() => _future = _syncApi?.folderErrors(...))` — uma expressão de atribuição
         (`a = b`) tem como valor o próprio `b` (aqui, o `Future` retornado), e um corpo de seta
         (`() => expr`) é `() { return expr; }`: a closure retorna esse `Future` de verdade quando
         chamada, mesmo tipada estaticamente como `VoidCallback` (a tipagem `void` não apaga o
         valor em runtime). O `State.setState` do próprio Flutter framework captura o retorno via
         `dynamic` e lança essa exceção sempre que for um `Future` — checagem só ativa em modo
         debug/assert, por isso nenhum teste automatizado do projeto pegou isso antes. **O mesmo
         padrão exato existia em mais 3 lugares** (`sync_conflicts_screen.dart`,
         `sync_versions_screen.dart`, e a já removida `sync_folder_tree_screen.dart`) — todos
         corrigidos trocando pra forma de bloco (`setState(() { _future = ...; })`). Regressão
         coberta por `test/set_state_future_test.dart` (widget test isolado, não depende de
         Riverpod/API real: reproduz a forma exata com um `StatefulWidget` mínimo, confirma que a
         versão em seta lança `FlutterError` contendo `"returned a Future"` e a versão em bloco não
         lança nada).
      2. **Navegação do desktop redesenhada por pedido explícito do usuário**: a navegação
         "clicar no card abre um navegador de arquivos" (`SyncFolderBrowserScreen`, adicionada na
         rodada anterior) foi removida por completo — usuário definiu que **o app desktop não deve
         servir para navegar em pastas**, só mostrar detalhes da sincronização. A árvore de itens
         ignorados (antes uma tela separada, `sync_folder_tree_screen.dart`, alcançada pelo menu
         "...") também deixou de ser uma tela — as duas telas foram deletadas e fundidas: cada
         `_FolderCard` da tela Sincronização agora é um `ExpansionTile` (`sync_folders_screen.dart`)
         que, ao expandir, busca a árvore real da pasta sob demanda (`SyncApi.folderTree`, só na
         primeira expansão daquele card específico) e a renderiza inline, com o mesmo
         `_TreeNodeTile` recursivo (itens ignorados esmaecidos, sem `onTap`/checkbox) movido pra
         dentro do mesmo arquivo.
      3. **Paridade de erros de sincronização na web** (confirmado com o usuário): a web nunca teve
         nenhuma tela pra ver detalhe de erro por arquivo — só um rótulo "Erro" pequeno junto do
         nome da pasta, que some assim que o problema passa. Novo `SyncFolderErrors.vue` (mesmo
         esqueleto de `SyncFolderConflicts.vue`), `api.listErrors()`
         (`GET /api/sync/folders/{id}/errors`, endpoint já existente desde a rodada anterior), nova
         rota `folders/:id/errors`, novo link "Erros" em `SyncFolders.vue` (só visível quando a
         pasta está em erro). Aproveitado pra corrigir um wart pré-existente: `liveState` guardava a
         string já **traduzida**, dificultando comparar contra `'error'` de verdade — passou a
         guardar o estado bruto e traduzir só na hora de exibir, mesma separação bruto/traduzido que
         o app desktop já usava.
      `flutter analyze`/`flutter test` (incluindo o novo teste da Seção A) e `go build`/`go vet`
      limpos; `pnpm run typecheck`/`pnpm run build` do frontend Vue limpos; rebuild completo do
      binário Go + imagem Docker + container (frontend embutido via `go:embed`); app desktop
      recompilado e relançado do zero, log sem exceções, reconectou sozinho depois da recriação do
      container do backend.
- [x] **Retoques de polimento pós-uso real + crash de rota + ignorar via árvore (2026-09-05)**:
      sequência de ajustes pontuais do desktop, todos a partir de feedback direto usando o app de
      verdade.
      1. **Crash real `GoException: no routes for location: /`** — app derrubava logo na
         inicialização, antes de qualquer tela real aparecer (confirmado no log: nem o Syncthing
         local chegava a subir). Causa: a resolução de rota inicial do `go_router` não vem só de
         `initialLocation: '/login'` — quando o `refreshListenable` dispara muito cedo (a
         restauração de sessão salva, `restore()`, roda em paralelo antes do primeiro frame), o
         redirect pode ser reavaliado contra a rota padrão da própria plataforma (`"/"`,
         `PlatformDispatcher.defaultRouteName`), que não bate com nenhuma rota declarada. O redirect
         só tratava `/login` explicitamente; uma sessão já logada caindo em `/` simplesmente não
         redirecionava, e o `go_router` tentava casar `/` contra as rotas e quebrava. Corrigido
         extraindo a decisão pra uma função pura `loginRedirect()` (`router.dart`,
         `test/router_test.dart`) que agora também manda `/` pra Sincronização quando logado — falha
         confirmada via `git stash` (o teste nem compilava sem a função).
      2. **Preferências**: o efeito visual (ripple) padrão do Material 3 nos `Switch` era um círculo
         grande e chapado, destoando do resto do tema — suavizado com um `SwitchThemeData` de
         overlay leve (`app_theme.dart`).
      3. **Linha de cada pasta sincronizada** com espaço vertical exagerado — `tilePadding` do
         `ExpansionTile` reduzido e `visualDensity: compact` (`sync_folders_screen.dart`).
      4. **Atividade só mostrava erros/progresso, nunca sucesso**: sincronizações de arquivo
         individual (`ItemFinished`) já apareciam, mas a transição de pasta pra `idle` (= terminou
         de sincronizar) era descartada de propósito como "não é atividade". `describeSyncEvents()`
         ganhou um parâmetro `previousState` — reporta "sincronização concluída" só quando o `idle`
         vem logo depois de um estado realmente ativo (`syncing`/`scanning`/`sync-preparing`),
         ficando em silêncio pra uma re-verificação de rotina (`idle`→`idle`) ou uma espera que
         simplesmente desiste (`sync-waiting`/`scan-waiting`→`idle`) — senão toda re-varredura
         periódica viraria uma linha de "concluído" na tela.
      5. **Ajustes visuais da barra superior**, em cima do que já existia desde a rodada anterior
         (fonte +20% em todo o app via `MediaQuery.textScaler`, aplicado em `main.dart`): testei um
         visual tipo botão (fundo preenchido em "Nova pasta", destaque atrás da aba selecionada) —
         **rejeitado** ("não parecer botão, pode ficar só texto"), revertido pra texto puro. Depois,
         unificado: "Nova pasta" e as 3 abas usam a mesma cor (`onSurface`, a mesma dos textos
         comuns do app — não mais `onSurfaceVariant`, considerada escura demais) e o mesmo peso de
         fonte, sem diferença nenhuma entre selecionado/não selecionado; o sublinhado embaixo da aba
         atual passou a ser o **único** sinal de seleção (aumentado em duas rodadas: 2x20 → 3x36 →
         3x52).
      6. **Árvore ganhou clique direito**: usuário perguntou se dava pra ignorar um arquivo/pasta
         direto pela árvore — não dava (é somente leitura desde a Seção 4 da rodada anterior). Novo
         menu de contexto por nó (`_TreeNodeTile`, `sync_folders_screen.dart`) com
         "Ignorar"/"Parar de ignorar", escrevendo na mesma lista de padrões que o diálogo de texto
         livre já usa. Lógica de decisão extraída como função pura `toggleIgnorePattern()`
         (`sync/ignore_patterns.dart`, testada em `test/ignore_patterns_test.dart`): pasta/arquivo
         ainda não ignorado ganha um padrão novo com o caminho exato (`/caminho`, "enraizado" —
         casa só aquele item, não homônimos em outro lugar da árvore); se já ignorado por esse mesmo
         padrão exato, remove (desfaz); se ignorado por um padrão mais amplo (ex: `*.tmp`), adiciona
         uma negação (`!/caminho`) no final em vez de adivinhar qual padrão apagar — o último padrão
         que casar sempre vence. Depois de alternar, a árvore é recarregada pra refletir o novo
         estado na hora. Removida também a animação de abrir/fechar desse menu (`popUpAnimationStyle`
         zerado) — sem isso, a rota animada engolia o scroll do mouse sobre a árvore enquanto a
         transição rodava, lido como "não consigo rolar com o menu aberto".
      `flutter analyze`/`flutter test` limpos a cada mudança (46 testes ao final, todos os novos
      confirmados falhando sem o fix correspondente via `git stash` onde aplicável); app desktop
      recompilado e relançado do zero após cada mudança, log sem exceções.
- [x] **Rename pra "File Browser Sync" + "Permanecer conectado" de verdade (2026-10-09)**: dois
      pedidos do usuário no mesmo dia.
      1. **Nome do produto decidido**: "File Browser Sync" (era "Levia", placeholder — ver
         `CLAUDE.md`). **Achado no caminho**: o template HTML de produção real é
         `frontend/public/index.html` (usado pelo build do Vite, via `vite.config.ts`'s
         `rollupOptions.input`), **não** `frontend/index.html` (só usado por `vite dev` — editar
         esse primeiro não tem efeito nenhum no que o backend Go realmente serve, já que
         `http/static.go` processa `public/index.html` como um `html/template` com delimitador
         `[{[ ]}]`). Tela de login web também ganhou a mesma composição visual da do app desktop
         (emblema circular com ícone de pasta no lugar da logo customizável, spinner de carregamento
         no botão — antes não tinha nenhum feedback visual durante o login).
      2. **"Permanecer conectado" não existia em lugar nenhum**: nem a web nem o desktop ofereciam
         essa opção — a sessão era sempre (desktop) ou quase sempre (web, até o token de 2h expirar)
         persistida, sem escolha. Pior: **o "lembrar login" do desktop nunca funcionou de verdade
         pra o caso que mais importa** — o token do backend sempre expirava em ~2h
         (`DefaultTokenExpirationTime`), então `restore()` só conseguia renovar com sucesso se o app
         fosse reaberto DENTRO dessa janela; fechar o notebook de um dia pro outro sempre caía de
         volta na tela de login, mesmo com a sessão "lembrada" salva em disco.
         Corrigido na raiz: `loginHandler` (`http/auth.go`) agora lê um campo `remember` do corpo do
         login (lido de forma genérica, sem acoplar a um método de auth específico — o corpo é lido
         uma vez, guardado em buffer, e devolvido intacto pra `Auther.Auth` continuar decodificando
         normalmente) e emite um token de ~30 dias em vez do padrão curto quando `true`, carimbando a
         escolha nas claims do próprio JWT (`authToken.Remember`). `renewHandler` lê essa claim de
         volta (passada through `withUser` via o slot genérico `data.raw`, mesmo padrão já usado por
         outras rotas pra seu próprio estado transiente) — sem isso, um token de 30 dias cairia
         silenciosamente pro padrão curto na primeira renovação automática (o caso comum: o app/aba
         fica aberto por mais de 1h), quebrando o recurso na prática mesmo com o login inicial
         certo. Web (`Login.vue`/`auth.ts`): novo checkbox, marcado por padrão; decide ANTES de
         `parseToken` rodar se o token vai pro `localStorage` — `parseToken` em si só continua
         ATUALIZANDO o `localStorage` se já havia algo lá, nunca começa uma persistência nova
         sozinho, pra uma renovação automática em segundo plano não transformar silenciosamente um
         login "não lembrar" em persistente. Desktop (`session_provider.dart`/`login_screen.dart`):
         mesmo checkbox; `remember: false` agora pula `TokenStore.save()` e o hook de
         persistir-a-cada-renovação por completo, não só "salva e esquece".
      Testado em toda camada: `http/remember_test.go` (login emite a validade certa pra
      `remember` true/false; renovação de cada tipo preserva sua própria validade) contra o backend
      real reconstruído (confirmado por decodificação manual do JWT via `curl`: `remember=true` →
      expira em 720h/30 dias, `remember=false` → 2h, e a renovação de um token "lembrado" preserva
      as 720h); `session_provider_test.dart` (2 casos novos: não persiste com `remember: false`,
      e não falha mesmo com um `TokenStore` que lançaria exceção — prova que a persistência é
      genuinamente pulada, não tentada e engolida) contra o Docker real; `lv_api_client`'s
      `integration_test.dart` (2 casos novos, decodificando o JWT real pra conferir as duas
      validades). Tudo confirmado falhando sem o fix via `git stash`. `flutter analyze`/`flutter
      test`, `go build`/`vet`/`test`, `pnpm typecheck`/`build` limpos; rebuild completo do Docker e
      do app desktop, ambos relançados do zero, log sem exceções.

- [x] **Idioma e tema escolhidos pelo usuário no app desktop (2026-10-27/28, versão 0.3.7)**:
      Conta → Preferências ganhou **Idioma** (Automático / Português / English) e **Tema**
      (Automático / Claro / Escuro). Muda na hora, sem reiniciar, e fica no `preferences.json`
      (`language`, `themeMode`), lido antes do primeiro quadro — o app abre direto no que foi
      escolhido, sem piscar. Automático = inglês só se o sistema estiver em inglês; qualquer outro
      idioma cai para português. Decisão completa em `docs/decisoes/idioma-e-tema.md`.
      Os 394 textos da interface vivem em `lib/l10n/parts/<área>_{pt,en}.json` (a fonte);
      `merge_parts.py` gera os `.arb` e `flutter gen-l10n` o Dart — os gerados nunca se editam à
      mão. Fora de widget (notificação, bandeja, serviço) o acesso é `appStrings`, não
      `context.l10n`. Os textos compartilhados com o Android (`lv_api_client`: `sync_copy.dart`,
      `friendly_error.dart`) passaram por `LvCopyLanguage.pick(pt, en)`, que o desktop troca
      (e o Android também, desde 2026-10-29 — ver o item seguinte). Também ficam de fora, de propósito: o instalador do
      Windows, a descrição do tipo `.fbsync` no registro (comparada com `reg query` a cada início)
      e as entradas de Atividade já gravadas (o store guarda a frase pronta, no idioma de quando
      aconteceu).
      Validado: `flutter analyze` limpo no desktop e no Android, `dart test` do `lv_api_client`
      (58 ok), `flutter test` do desktop verde — exceto `open_path_test`, falha **anterior e sem
      relação** com esta mudança (ver "Observações em aberto" abaixo). Teste ao vivo contra o
      servidor local num X separado (`Xephyr :5` + `GDK_BACKEND=x11`, porque clique sintético não
      chega à janela numa sessão Wayland): Sync/Activity/Trash/Account, diálogo de pasta, menu da
      pasta e versões anteriores em inglês; troca pt ↔ en na hora, inclusive nos textos
      compartilhados ("184,4 GB" × "184.4 GB"); claro ↔ escuro na hora e salvo; menu e dica da
      bandeja mudando de idioma junto, lidos via DBus; `en_US` → inglês e `fr_FR` → português no
      modo automático.

- [x] **Cada app mostra primeiro o que está naquele aparelho (2026-10-30)**: `GET
      /api/sync/folders` devolve todas as pastas da conta, e os apps desenhavam um cartão igual
      para cada uma — a que roda aqui e a que foi sincronizada em outro aparelho. No Android a
      segunda aparecia como "Não sincroniza neste celular" e o menu dela oferecia Pausar e
      "Parar de sincronizar" (que apagava a pasta **do servidor**), sem nenhuma forma de
      trazê-la para cá. Agora cada tela responde a uma pergunta só: no Android **Arquivos** são
      as pastas deste celular (navegáveis do disco, sem rede), **Arquivos do servidor** é o
      navegador de antes (quinto lugar da gaveta) e **Sincronização** lista só o que está na
      conta e não aqui, com "Sincronizar neste celular"; no desktop a aba Sincronização ficou só
      com as daqui e a aba nova **Outros aparelhos** (`Ctrl+2`) é o complemento. Adotar uma
      pasta **não chama nada no servidor** — ela já é oferecida a todos os aparelhos do dono
      desde o pareamento, falta só a metade local (`linkLocalFolder` / `adoptFolder`). Pasta
      compartilhada sem cópia local, que os dois apps escondiam, passa a aparecer — era a única
      razão de o Android nunca conseguir sincronizar uma. O texto **nunca nomeia o outro
      aparelho** ("Na sua conta, não neste celular"): o servidor não guarda essa relação e o
      `devices[]` da config do Syncthing diz quem *pode*, não quem *registrou* — ver
      `docs/decisoes/pastas-por-aparelho.md`. Validado: `analyze` limpo e suíte verde nos dois
      apps (41 e 141), APK de release compilando; testes novos em `files_screen_test.dart`
      (inclusive que "parar neste celular" não dispara nenhum `DELETE`),
      `sync_folders_screen_test.dart` e `other_devices_screen_test.dart`, mais os de integração
      real de adoção nos dois `sync_coordinator_test.dart`. **Falta a prova num aparelho.**

- [x] **Navegação do Android igual à da web: gaveta à esquerda (2026-10-29)**: o app abria em
      Arquivos com as opções espalhadas à direita (um ícone de sincronização e um `⋮` com
      Preferências/Sair) e as telas se alcançavam em cadeia — Sincronização só por Arquivos,
      Lixeira só por Sincronização. Agora tem um `≡` no canto superior esquerdo que abre uma
      gaveta com os mesmos quatro lugares da barra lateral da web, na mesma ordem e com as mesmas
      palavras: Arquivos, Lixeira, Sincronização, Minha conta. No rodapé, o espaço usado, com o
      mesmo texto (`diskUsageText`) e as mesmas cores da web (ocre em 90%, vermelho em 97%) — o
      app nunca tinha mostrado isso. Os quatro são destinos de topo: trocam entre si, nunca
      empilham, e o voltar do Android leva a Arquivos (dentro de uma subpasta ele continua subindo
      um nível). "Sair da conta" saiu do `⋮` e foi para **Minha conta** (a antiga tela de
      Preferências, rota `/preferencias` → `/conta`), que é onde a web o pôs ao tirá-lo da barra
      lateral. O widget mora no app, não no `lv_ui`: o desktop navega por abas, não por gaveta.
      Validado: `flutter analyze` limpo, `flutter test` verde (34), APK de release compilando.
      Testes novos: `app_drawer_test.dart` (os quatro itens na ordem, o item marcado, o rodapé com
      e sem cota) e, no `widget_test.dart`, que Arquivos abre com o `≡` e sem o `⋮`.
      **Falta a prova num aparelho**, junto com a do idioma/tema.

- [x] **Idioma e tema no Android, iguais aos do desktop (2026-10-29)**: o app do celular não
      tinha nada disso — nenhum `flutter_localizations`, nenhuma tela de preferências, ~150 textos
      em português no meio do código, e o tema seguia o sistema por acidente (`main.dart` definia
      `theme`/`darkTheme` e omitia `themeMode`). Agora tem as mesmas duas escolhas, com a mesma
      máquina do desktop copiada peça por peça: `lib/l10n/parts/<área>_{pt,en}.json` →
      `merge_parts.py` → `flutter gen-l10n`, `lib/src/preferences/` com o mesmo `preferences.json`
      (`language`, `themeMode`) lido antes do primeiro quadro, e `lib/src/l10n/l10n.dart` com
      `context.l10n` / `appStrings` / `applyAppLocale`. Preferências é uma rota própria
      (`/preferencias`), aberta pelo menu `⋮` de Arquivos e empilhada com `context.push` para o
      voltar do Android funcionar sozinho; a forma é lista + diálogo, não o `DropdownButton` do
      desktop. O `LvCopyLanguage` do `lv_api_client` passou a ser trocado pelos dois apps.
      **O isolate do WorkManager lê o `preferences.json` por conta própria** e aplica o idioma no
      começo de cada passada — sem isso a notificação de falha sairia sempre em português; o nome
      do canal de notificação, que o Android grava na primeira criação, continua no idioma de
      então (limite aceito). Ficam de propósito em português: o `(conflito …)` do nome do arquivo
      de conflito (nome em disco) e o que o servidor já manda pronto.
      Validado: `flutter analyze` limpo e `flutter test` verde no Android (28 ok), no desktop
      (137 ok) e no `lv_api_client` (60 ok), APK de release compilando. Testes novos:
      `app_locale_test.dart`, `app_preferences_test.dart`, `preferences_screen_test.dart` e dois
      casos no `widget_test.dart` (login em inglês, tema escuro salvo). **Falta a prova num
      aparelho** — trocar idioma e tema no emulador, junto com a Fase 2.3 de docs/historico/plano-lancamento-2026-10.md.

- [x] **Backlog da revisão de setembro atacado e 0.3.7 publicado (2026-10-28)**: a revisão nunca
      tinha sido conferida contra o código depois de escrita — ver a seção "Reconciliação com o
      código" em `docs/revisao-2026-09.md`, que marca 14 itens já feitos (as três de alta
      prioridade entre eles), 5 caducados e 8 abertos de verdade. Destes, foram feitos:
      **Android avisa quando a sincronização em segundo plano para** (`sync/sync_failure_notice.dart`):
      cada passada grava sucesso/falha num arquivo, porque o isolate do WorkManager nasce sem
      memória da anterior; três falhas seguidas (~45 min) põem uma notificação, uma só não põe (o
      WorkManager já repete sozinho), o aviso sai **uma vez por sequência** e a primeira passada
      boa o remove. A regra é função pura e testada. Exigiu `POST_NOTIFICATIONS` no manifesto e
      `isCoreLibraryDesugaringEnabled` no `build.gradle.kts` — sem este o build para em
      `:app:checkReleaseAarMetadata`, não na compilação.
      **Backup da galeria passou a levar vídeos**, que a tela já prometia e o motor não fazia
      (`RequestType.image`). Ligar vídeo esbarrava no achado #27 (envio inteiro em memória),
      adiado justamente por só haver fotos, então o envio virou fluxo a partir do arquivo que o
      MediaStore tem em disco (`FilesApi.uploadStream` → `LvApiClient.postStream`, com
      content-length). Precisou de `READ_MEDIA_VIDEO` no manifesto: sem ela o Android 13+ não
      devolve vídeo nenhum, sem erro.
      **Lista de dispositivos da web viva** (atualiza a cada 10 s, silenciosamente) — não pelo
      WebSocket que a revisão sugeria, porque aquele feed descarta de propósito todo evento sem
      escopo de pasta (pode carregar o Device ID real de um peer); polling é o que o
      `PairDevice.vue` já faz pelo mesmo motivo. **Aviso de logout do login web** com `role="alert"`
      (`status` é polite e não é anunciado quando o elemento já existe na primeira renderização).
      **`EnsureFolderSyncSettings` paralelo**, com `errgroup` limitado a 8 — limitado porque roda
      sobre o servidor inteiro a cada boot; ganhou o primeiro teste que a função já teve, com duas
      pastas de configurações diferentes, passando com `-race`.
      Publicado: `.deb`, AppImage e **APK (pela primeira vez)** em 0.3.7 em `dist/apps`. O `.exe`
      do Windows continua em **0.3.6** — só sai de `scripts/package-windows.ps1`, numa máquina
      Windows. Atenção ao rodar `scripts/publish-apps.sh` no Linux: ele apaga o `.exe` que não vai
      repor, e o antigo precisa ser recolocado à mão para a página Dispositivos não ficar sem
      nenhuma opção de Windows.

### Observações do teste ao vivo de 0.3.7 — todas fechadas em 2026-10-28

Vistas durante a validação acima e **não** causadas por ela:

1. **`open_path_test` falhava no Linux — o teste estava errado, não o código.** Ele esperava
   `null` de `nearestExistingPath('/nao/existe/nada.txt')`, mas a raiz `/` existe aqui e a função
   para nela e devolve `'/'`; só um drive do Windows não montado não tem ancestral nenhum. O que o
   teste garante — que o laço para quando o pai deixa de mudar — segue coberto nos dois sistemas,
   agora cada um com o resultado que lhe cabe. Era a única falha da suíte do desktop.
2. **"debian-bruno (este computador)" duas vezes.** O rename do `applicationId` (2026-10-27) mudou
   o diretório de suporte do app, logo o `homeDir` do Syncthing local, logo a identidade: o
   computador pareou de novo com Device ID novo e o mesmo hostname. Confirmado na máquina — o
   pacote antigo `levia-desktop` 0.3.6 continua instalado em `/opt/levia-desktop`, com um Syncthing
   **órfão** rodando desde 26/10 (identidade `NMJC7T3…`, 2 pastas) enquanto o app novo tem outra
   identidade e nenhuma pasta; a entrada de autostart `com.levia.levia_desktop.desktop` ainda
   aponta para um caminho que não existe mais. Nunca houve dois Syncthing sobre as mesmas pastas.
   Como o servidor nunca devolve o Device ID real (`redactDevice`), o app não tinha como se
   reconhecer e rotulava pelo hostname — por isso as duas linhas. Correção: o `id` opaco do
   `DeviceLink` passou a ser gravado no próprio marcador de pareamento
   (`SyncCoordinator.pairedDeviceLinkId`) e `thisDeviceLinkId` (`sync/this_device.dart`, função
   pura e testada) decide a linha; com dois computadores de mesmo nome e nenhum id guardado,
   **nenhuma** linha recebe o rótulo, e a data de pareamento, agora mostrada em toda linha, é o que
   as distingue. Deduplicar por hostname no servidor foi descartado: dois PCs com o mesmo nome são
   legítimos, e apagar um `DeviceLink` por heurística tiraria pastas de um aparelho em uso.
3. **Conta dizia "1 arquivo apagado na lixeira" com a aba Lixeira vazia.** Não há divergência no
   servidor: `Usage` e `ListTrash` (`sync/versionprune.go`) saem do mesmo `collectVersions` +
   `trashOf`, raiz virtual "home" incluída — um é `len()` do outro. A causa estava no app:
   `TrashScreen._load` devolvia **lista vazia** quando a sessão ainda não tinha cliente, e a tela
   renderizava "A lixeira está vazia" — uma afirmação sobre o servidor feita sem falar com ele.
   Agora esse caminho lança e cai no estado de erro, com "Tentar de novo". O mesmo descuido existia
   em `SyncVersionsScreen._load` e foi corrigido junto.
4. **Janela que só aparecia na segunda abertura: artefato do ambiente de teste.** Reproduzido o
   lançamento normal (Wayland, sem forçar `GDK_BACKEND=x11`) com o usuário olhando a tela: a janela
   aparece de primeira. O sintoma era do `Xephyr`/X11 forçado usado para conseguir clique sintético.

## Fase 4 — status (app Mobile Flutter, Android)

- [x] Toolchain Android instalado localmente (SDK + JDK 17 — não vinham com o Flutter neste
      ambiente; caminhos e detalhes em `CLAUDE.md`).
- [x] `apps/mobile` criado e integrado ao workspace: MVP de leitura (login + navegador de arquivos
      somente leitura), reaproveitando a mesma forma já validada no desktop (telas praticamente
      idênticas, já que a lógica de sessão/navegação não depende de Syncthing local nesse estágio).
- [x] `AuthApi.connect()` extraído pro `lv_api_client` (fallback https→http) — antes só existia
      duplicado dentro do app desktop; agora os dois apps compartilham a mesma correção.
- [x] Build de APK debug validado (`flutter build apk --debug`), `flutter analyze` limpo,
      `flutter test` passando (unidade + integração real contra o backend Docker).
- [x] Testado num emulador Android real (AVD `levia_test`, Android 16/API 36, sem aceleração
      gráfica de hardware — só `swiftshader`/software rendering, mas funcional): login (com
      `10.0.2.2`, o alias do emulador pro `localhost` do host), navegação de pastas (incluindo pra
      dentro de uma pasta já sincronizada via Syncthing, mostrando o `.stfolder`), e logout — tudo
      contra o backend Docker real, não mocado.
- [x] `PollingSyncEngine` + `SyncCoordinator`: sincronização mobile sem Syncthing local — decisão
      tomada com o usuário de generalizar de "auto-upload de fotos" pra sincronização periódica de
      qualquer pasta escolhida (mesmos 3 modos do desktop: bidirecional/somente-envio/somente-
      recepção), via polling REST (`/api/resources`, sem TUS) em vez de rodar Syncthing em segundo
      plano no Android (inviável — exigiria um serviço em primeiro plano com notificação
      persistente, reintroduzindo o problema de expor o Syncthing pro usuário).
      Tela `SyncFoldersScreen` completa: escolher pasta do aparelho (`file_picker`, retorna caminho
      real via SAF, não URI opaca — validado no emulador), criar/listar/pausar/deletar, sincronizar
      manualmente (uma pasta ou todas). Escopo v1: pastas sem subpastas (subpastas passaram
      a sincronizar em 2026-11-27: chaves relativas, `"Viagem/foto.jpg"`, no `PollingSyncEngine`).
      Proteção equivalente ao `.stfolder` implementada do zero do lado do aparelho (marcador
      próprio, já que não tem o Syncthing pra fazer isso) — um bug real foi pego pelos testes:
      o scan remoto não excluía o `.stfolder` do servidor, tratando-o como arquivo comum e
      apagando-o na primeira sincronização; corrigido.
      9 testes de integração reais (mobile) + 5 (desktop, confirmando que nada quebrou) + 13
      (lv_api_client) passando contra o backend de verdade.
- [x] `WorkManager` (sincronização automática periódica em segundo plano, a cada 15min — mínimo do
      Android) implementado: `CredentialStore` guarda usuário/senha criptografados (Android
      Keystore via `flutter_secure_storage`, salvos no login e apagados no logout) pra o isolate de
      background conseguir logar sozinho sem estado do app em memória.
      Um bug real foi pego só testando no dispositivo (não pelo `flutter analyze`):
      `Workmanager().initialize()` precisa do `WidgetsFlutterBinding` já inicializado, e estava
      sendo chamado antes de `runApp()` — sem o fix, a chamada lançava uma exceção não tratada
      logo na abertura do app (silenciosa o bastante pra não travar a UI, mas o WorkManager nunca
      chegava a inicializar de verdade). Corrigido com `WidgetsFlutterBinding.ensureInitialized()`
      explícito no `main()`.
      **Validado de ponta a ponta**: confirmado via `adb shell dumpsys jobscheduler` que a tarefa
      periódica é registrada de verdade no sistema após o login, e confirmado o disparo *natural*
      (não forçado) do WorkManager com o app fechado (`am kill`, sem UI aberta) sincronizando de
      verdade — 4 fotos pendentes apareceram no servidor sem nenhuma ação manual, ~15min após o
      login. `adb shell cmd jobscheduler run -f` **não** serve pra testar isso adiantado: o
      WorkManager tem sua própria checagem interna de "é cedo demais" (`WM-WorkerWrapper: Delaying
      execution ... because it is being executed before schedule`) que ignora o forçamento do
      JobScheduler — só dá pra validar esperando a janela real (15min) ou trocando por um
      `OneTimeWorkRequest` temporário só pra teste.
      Um bug real só apareceu testando com o app de fato fechado (não pelo `flutter analyze` nem
      pelos testes de integração, que sempre rodam em foreground): `PhotoSyncEngine.syncOnce()`
      chamava `PhotoManager.requestPermissionExtend()` incondicionalmente, e esse método do
      `photo_manager` precisa de uma `Activity` internamente (`PermissionsUtils.getAuthValue`
      guarda o contexto via `withActivity(activity)`) — no isolate headless do WorkManager não
      existe Activity nenhuma, e a chamada lançava `NullPointerException` sempre, sem exceção
      Dart nenhuma até adicionar log explícito no `catch` (o log anterior era `catch (_) { return
      false; }`, mudo). Corrigido com um parâmetro `requestPermission` em
      `PhotoSyncEngine.syncOnce()` (propagado via `SyncCoordinator.isBackground`): em primeiro
      plano continua chamando `requestPermissionExtend()` normalmente (pra UX de permissão
      negada); em background chama `PhotoManager.setIgnorePermissionCheck(true)` em vez disso —
      exatamente o cenário que a própria documentação do pacote descreve pra "background
      service", já que a permissão do Android já foi concedida em primeiro plano antes.
- [x] Auto-upload de fotos: atalho na tela de sincronização (ícone de câmera) que já pede a
      permissão certa e pré-preenche nome/pasta/modo (somente-envio).
      **Descoberta importante no caminho**: a abordagem original (escolher a pasta DCIM/Camera via
      `file_picker`/SAF, igual a qualquer outra pasta) não funciona — confirmado no aparelho que o
      Android recusa acesso via `dart:io` a pastas de mídia gerenciadas mesmo com a permissão do
      seletor concedida ("Permission denied", até rodando como o próprio processo do app via
      `adb shell run-as`). Corrigido trocando pra `PhotoSyncEngine`, um motor separado que fala
      com o MediaStore via `photo_manager` em vez de filesystem — envia por `AssetEntity.id`
      (não por caminho/nome de arquivo, que não são estáveis do jeito que precisamos aqui).
      `SyncCoordinator` decide qual motor usar por pasta com base num sentinel
      (`mediaStorePhotosSentinel`) no lugar de um `localPath` de verdade.
      Validado no aparelho de ponta a ponta: duas fotos reais (indexadas via media scan) subiram
      corretamente, uma segunda passada não duplicou a primeira, e uma foto nova adicionada depois
      foi detectada e enviada sozinha.
- [x] **Reskin visual estilo ownCloud/Nextcloud Android** nas 3 telas (login, arquivos,
      sincronização), mesma técnica do reskin do desktop (`LeviaAppBar`,
      `SyncFolderIcon`/`SyncStatusVisual`), duplicada em `apps/mobile/lib/src/widgets/` em vez de
      promovida a `lv_ui` compartilhado — cada app tem seu próprio `pubspec`/árvore de widgets e o
      componente é pequeno demais pra valer a fricção de compartilhar agora.
      `SyncStatusVisual` do mobile é mais simples que a do desktop: só pausada/ativa, já que o
      mobile usa `PollingSyncEngine` (sem Syncthing local, ver `docs/arquitetura.md`) e não tem
      feed de eventos em tempo real com estados como "escaneando"/"sincronizando". Login
      redesenhado em tela cheia (sem card flutuante, o mobile já ocupa a largura toda) com o mesmo
      bloco de marca sólido no topo do assistente de conexão do app Nextcloud/ownCloud Android.
      Validado: `flutter analyze` limpo, `flutter test` (unitário de widget + `--run-skipped` com
      os testes de integração real contra o container Docker e o `PollingSyncEngine` real, 9
      testes no total) passando.
| **3 — App Desktop Flutter** | MVP leitura (login, navegador, preview) → `SyncthingLocalEngine` real + wizard de pareamento + pastas sincronizadas | Instalar em Windows/Linux, parear, editar arquivo local, refletir no servidor |
| **4 — App Mobile Flutter** | Reuso de `lv_core`/`lv_ui`; `ApiPollingEngine`, auto-upload de fotos (WorkManager), pareamento adaptado (SAF) | Foto tirada no Android aparece no servidor sem ação manual |
| **5 — Robustez cross-stack** | ✅ WebSocket de eventos em tempo real, conflitos/versionamento completos (backend + Desktop); painel de status/logs do motor Syncthing (web, admin-only). ⬜ Mobile fica de fora por decisão do usuário — não roda Syncthing local, sem conflitos/versões reais do Syncthing pra expor. | ✅ Conflito real resolvido via API (`manter`/`descartar`); progresso em tempo real na UI do Desktop (status ao vivo por pasta via WebSocket) e painel admin na web. |
| **6 — Empacotamento** | ✅ Docker de produção (`docker compose up -d`, Syncthing embutido); ✅ instaladores `.deb` e AppImage Linux (`scripts/package-linux.sh`, `scripts/package-linux-appimage.sh`); ✅ AAB assinado Android; ✅ instalador `.exe` do Windows (Inno Setup, por usuário —
`scripts/package-windows.ps1`), que cumpre o papel do MSIX: ele foi **descartado** porque a
sandbox atrapalha o Syncthing local, as pastas escolhidas pelo usuário, o autostart e a associação
de arquivo (ver `docs/decisoes/app-windows.md`). ✅ `REVISAO-DE-PROJETO.md` (auditoria completa, `docs/revisao-2026-09.md`, 30/35 achados de código corrigidos) e acessibilidade incorporada a ela. | ✅ `docker compose up -d` único sobe tudo, validado do zero; AppImage gerado roda de verdade (processo real montado via FUSE); auditoria de código 100% rodada e 30 dos 35 achados corrigidos com teste de regressão, os 5 baixos restantes deliberadamente adiados (motivo em cada item); instalador do Windows instalado e rodado de verdade (atalhos do Menu Iniciar abrindo e encerrando o app com o Syncthing). ✅ Fase completa. |

## Fase 5 — status (robustez cross-stack)

- [x] **Backend**: `GET /api/sync/events` (WebSocket) — long-poll único e compartilhado em
      `/rest/events` do Syncthing local (`sync/events.go`, `EventBroker`), com fan-out em memória
      pros assinantes; cada evento é filtrado pelos `STFolderID` do usuário autenticado antes de
      sair pelo socket — nunca vaza evento de pasta de outro dono (validado com dois usuários reais,
      cada um com sua própria pasta, conectados simultaneamente). Autenticação reaproveita o mesmo
      mecanismo que já existia pro terminal de comandos (`withUser`, cookie aceito em GET).
      `POST /api/sync/folders/{id}/conflicts/resolve` (`manter`/`descartar`, identifica o conflito
      pelo path relativo já que a listagem não tem ID opaco) e
      `GET/POST /api/sync/folders/{id}/versions[/restore]` (Syncthing "simple" versioner, `keep=5`
      por padrão em toda pasta nova — `.stversions/` fica dentro do Scope do dono, então já conta
      contra a cota sem precisar mexer em `quota/`). `GET /api/sync/engine/logs` (admin-only, ring
      buffer de 500 linhas em memória do stdout/stderr real do subprocesso).
      Tudo validado de ponta a ponta contra o Docker real (não só testes automatizados): conflito
      real criado e resolvido nos dois sentidos, versão antiga restaurada de verdade, eventos reais
      (`StateChanged`, `FolderScanProgress`, `FolderSummary`) recebidos ao vivo via um cliente
      WebSocket próprio (script Python, sem dependências — `wscat` não funcionou neste ambiente).
      **Descoberta importante**: o endpoint real do Syncthing pra versionamento é
      `/rest/folder/versions` — não existe `/rest/db/restore` no Syncthing v2. Outra: o versionador
      do Syncthing só age no lado que *recebe* uma mudança via sync de verdade (um segundo
      dispositivo/peer) — editar um arquivo direto pela API do próprio dono da pasta (mesmo com
      versionamento configurado) nunca gera versão antiga, porque não há "pull" nenhum acontecendo
      nesse caminho. Pra testar de verdade, ou se usa dois dispositivos Syncthing reais, ou (como
      feito aqui) se cria um arquivo em `.stversions/` manualmente com o nome exato que o versionador
      "simple" usa (`nome~AAAAMMDD-HHMMSS.ext`) pra validar a leitura/restauração via API.
- [x] **Fechando a lacuna acima (2026-09-03)**: usuário perguntou se um arquivo apagado sem querer
      pela web era recuperável — resposta original era "não, só pra mudanças recebidas via sync
      real". `sync/versionarchive.go` (novo) reimplementa a convenção `.stversions` do Syncthing por
      conta própria (nunca importa `lib/versioner` — regra já documentada no `CLAUDE.md`) e
      `Service.ArchiveBeforeWrite`/`ResolveSyncedPath` (novo em `service.go`) são chamados antes de
      toda escrita destrutiva na própria API HTTP do filebrowser: `resourceDeleteHandler`,
      `resourcePostHandler`/`resourcePutHandler` (overwrite), `patchAction` copy/rename com
      `override=true`, `tusPostHandler` com `override=true` (`http/resource.go`/`tus_handlers.go`).
      Cobre não só a web mas o app Android (sincroniza via `PollingSyncEngine` na mesma API, sem
      Syncthing local). Retenção reaproveita o `VersionsToKeep` já configurável por pasta, sem
      limite novo. Fail-safe: arquivamento que falha (ex: disco cheio) bloqueia a escrita com 507,
      nunca perde a garantia de versionamento silenciosamente. Testado com testes que falham sem o
      fix e passam com ele (`sync/versionarchive_test.go`, `http/resource_sync_archive_test.go`),
      verificado via `git stash`/remoção temporária das chamadas. Limitação conhecida, deliberada:
      copy/rename com destino sendo um diretório já existente só versiona o caso simples (destino
      de topo é um arquivo único) — merge recursivo de diretório não é coberto (ver `CLAUDE.md`).
- [x] **Desktop Flutter**: `SyncEventsClient` (novo, em `lv_api_client`, não em `lv_sync_engine` —
      o stream vem do backend remoto, não do Syncthing local do próprio device) com reconexão simples
      (`web_socket_channel`, sem backoff exponencial). `SyncFoldersScreen` mostra estado ao vivo por
      pasta (`StateChanged` → texto traduzido pro português, ex. "sincronizando"), e duas telas novas
      (`SyncConflictsScreen`, `SyncVersionsScreen`) acessíveis por ícones na lista de pastas —
      funcionais, sem polimento visual, mesma decisão já tomada antes pro resto do app desktop.
- [x] **Web**: nova aba "Sincronização" em Configurações, admin-only (`views/settings/SyncEngine.vue`,
      mesmo padrão visual das abas já existentes tipo `Global.vue`, sem reskin) — status do motor
      Syncthing + logs recentes, com refresh automático a cada 5s. Validado no browser real: aparece
      só pra admin, rota `/settings/sync-engine` redireciona pra `/403` pra usuário comum.
- [ ] **Mobile**: fora de escopo desta fase por decisão do usuário — sem Syncthing local, não tem
      conflitos/versionamento reais do Syncthing pra expor.
- [x] **Migração de versionamento pra pastas já existentes**: `Service.EnsureVersioning` roda em
      background a cada inicialização do backend (`cmd/root.go`, não bloqueia o servidor subir),
      percorre todos os usuários/pastas e aplica `defaultVersioning` via `PATCH
      /rest/config/folders/{id}` (idempotente — reaplica sem efeito se já estiver configurado).
      Validado reiniciando o container real: a pasta "Fotos" (criada antes dessa mudança existir)
      passou a ter `versioning type="simple"` no `config.xml` sem tocar no `<device>` já registrado.
- **Descoberta operacional** (fora do código do produto, mas relevante pra qualquer rebuild futuro):
  `CGO_ENABLED=0 go build -o filebrowser .` é obrigatório antes de `docker build` — a imagem final é
  `busybox:musl`, e um binário compilado sem essa flag (dinâmico contra glibc do host) falha com
  `exec: no such file or directory` mesmo existindo no caminho certo dentro do container. Já era
  assim pro binário do Syncthing (`scripts/build-syncthing.sh`); agora vale igual pro binário do
  próprio `filebrowser`.
- **Correção**: o item anterior desta seção relatava `DELETE .../folders/{id}?apagarArquivos=true`
  como não apagando o diretório físico — **era engano de teste, não bug real**. A limpeza manual
  desta sessão usou `?deleteFiles=true` (nome errado) em vez de `?apagarArquivos=true` (o parâmetro
  de verdade, `http/sync_handlers.go:131`), então a exclusão de arquivos nunca era ativada. Retestado
  com o nome certo: `DELETE .../folders/{id}?apagarArquivos=true` apaga o diretório de verdade
  (`os.RemoveAll`, `sync/service.go:196-204`), confirmado na pasta `./data/files` diretamente.
  Nenhuma correção de código foi necessária.

## Fase 6 — status (empacotamento)

- [x] **Docker de produção**: `server/compose.yaml` reescrito do zero — o herdado do upstream
      referenciava Redis e uma imagem publicada (`filebrowser/filebrowser:latest`), nada a ver com
      este produto. Agora sobe o serviço `server` com os 3 volumes nomeados, as env vars do
      Syncthing sidecar já embutidas, e `restart: unless-stopped`. **Validado de ponta a ponta**:
      `docker compose up -d --build` a partir de um estado 100% limpo (sem volumes préexistentes)
      cria a conta `admin` automaticamente (senha aleatória gerada e logada, comportamento padrão do
      filebrowser), sobe o Syncthing sidecar sozinho, healthcheck fica `healthy` — critério de aceite
      "`docker run` único sobe tudo" cumprido com um único `docker compose up -d`.
- [x] **Instalador desktop Linux (.deb)**: `scripts/package-linux.sh` — builda o release Linux
      (`flutter build linux --release`), embute o binário do Syncthing em `data/syncthing` ao lado
      do executável (ver próximo item), monta a árvore Debian (`.desktop`, ícone, symlink em
      `/usr/bin`) e empacota com `dpkg-deb`. Gera `dist/fbsync-desktop_<versão>_amd64.deb`.
- [x] **Instalador desktop Linux (AppImage)**: `scripts/package-linux-appimage.sh` — mesmo bundle
      e mesmo binário do Syncthing embutido do `.deb` (`data/syncthing` ao lado do executável,
      dentro de `usr/bin/`), empacotado como AppDir + `appimagetool`. `appimagetool` não é
      vendorizado no repo (binário externo, ~15MB) — o script baixa a build "continuous" oficial
      do GitHub uma vez e guarda em `dist/tools/` (fora do controle de versão), com confirmação
      explícita do usuário antes do download. Gera `dist/fbsync-desktop-<versão>-x86_64.AppImage`.
      Validado: o `.AppImage` gerado foi executado de verdade (processo real montado via FUSE em
      `/tmp/.mount_fbsync-*`, sem erro de renderização no log). O Windows ganhou instalador `.exe`
      em 2026-10-26 (`scripts/package-windows.ps1`, Inno Setup por usuário); o MSIX foi descartado
      por decisão registrada em `docs/decisoes/app-windows.md`.
      Ícone usado é o `ic_launcher.png` padrão do Flutter (mesmo do app mobile) — placeholder, até o
      usuário trazer identidade visual de verdade.
- [x] **Resolução do binário do Syncthing pra instalação real**: `syncthing_binary.dart`
      (`resolveSyncthingBinaryPath`) antes só sabia achar o binário de dentro do monorepo
      (`dist/syncthing/...`, hardcoded pra `flutter run`/`flutter build` num checkout). Agora checa,
      em ordem: variável de ambiente (`FBSYNC_SYNCTHING_BINARY`) → `data/syncthing` ao lado do
      executável (onde `package-linux.sh` bota) → o caminho antigo relativo ao monorepo (dev). Os
      três parâmetros de resolução (`executablePath`/`environment`/`workingDirectory`) são
      injetáveis só pra permitir teste unitário de verdade sem depender do executável real do test
      runner (`test/syncthing_binary_test.dart`, 3 casos, cobrindo os três caminhos).
- [x] **AAB assinado do Android**: keystore de release gerada (`android/levia-release.jks` +
      `android/key.properties`, ambos fora do controle de versão — `.gitignore` já cobria esse
      padrão, template padrão do Flutter). `build.gradle.kts` lê o `key.properties` se existir
      (com fallback pra chave de debug se não existir, preservando `flutter run --release` num
      checkout limpo). `flutter build appbundle --release` gerado e **verificado** com `jarsigner
      -verify -certs` (certificado `CN=Levia` de verdade na assinatura, não o de debug).
      **Importante, decisão do usuário**: essa é uma chave nova, gerada localmente agora — não é
      necessariamente a identidade definitiva pra publicar de verdade no Play Store. Guardar
      `levia-release.jks` e a senha em `key.properties` com segurança (backup fora deste
      checkout) é responsabilidade de quem for publicar; perder essa chave depois de publicada
      impede atualizar o app com a mesma identidade. Se preferir, pode gerar uma chave própria e
      substituir esses dois arquivos antes de publicar de verdade.
      **O levantamento do que a loja exige está em `docs/publicar-na-play-store.md`**
      (2026-11-11): a declaração do `MANAGE_EXTERNAL_STORAGE` pronta para o formulário, o
      formulário de dados, a custódia da chave — e o impedimento que ninguém tinha notado,
      que é o app se atualizar sozinho pelo APK, proibido para quem distribui pelo Play.
      Desde 2026-11-11 `scripts/publish-apps.sh` recusa publicar um APK que não esteja
      assinado com a chave de release, em vez de deixar essa conferência para a memória.
- [x] **`REVISAO-DE-PROJETO.md`**: auditoria completa (100% do código próprio do produto — não o
      `filebrowser` upstream herdado) rodada depois que os três reskins visuais (web, desktop,
      mobile) ficaram prontos. Relatório completo em `docs/revisao-2026-09.md`: 35 problemas de
      código (4 altos — dois deles corridas reais de concorrência no backend, `ConsumePairingToken`
      sem lock e `shareFolderWithDevice` com GET+PUT não atômico; um bug real no app desktop, botão
      "Criar" de nova pasta fica desabilitado por falta de `setState` reativo; uma suspeita forte,
      não reproduzida ao vivo, de que trocar de servidor no desktop deixa o pareamento local
      inconsistente), 16 sugestões visuais/UX, roteiro de 13 fluxos de teste manual, 16 sugestões
      de recursos/melhorias. `docs/PADROES_DO_PROJETO.md` reescrito junto: a versão anterior descrevia
      uma biblioteca de componentes (`.lv-cartao`/`LvCard`/`LvBadge`) que nunca foi construída dessa
      forma. **Auditoria de acessibilidade** incorporada como parte da Parte 2 (sugestões
      visuais/UX) do mesmo relatório, em vez de rodada separada — os achados de acessibilidade
      (labels ausentes no login web, navegação por teclado, `Semantics` nos apps Flutter) já estão
      listados lá.
      **Correção**: 30 dos 35 problemas de código corrigidos (todos os altos, todos os médios, 15
      dos 20 baixos), cada um com teste de regressão que falha sem o fix e passa com ele, validado
      contra o backend Docker real. Os 5 baixos restantes ficam deliberadamente adiados, motivo
      registrado em cada item de `docs/revisao-2026-09.md`. Em 2026-10-26, com uma máquina Windows
      disponível, **#24 e #30 foram corrigidos e validados lá** — restam 3 adiados: um exige
      refactor maior de injeção de dependência antes de ser viável, um já foi classificado "aceitável hoje" na própria revisão original, e um mitiga uma
      corrida rara que já tem tratamento de erro claro. As sugestões visuais/UX, o roteiro de teste
      manual e as sugestões de recursos seguem como backlog, não corrigidos nesta rodada.

## Status atual

- [x] Fase 0 iniciada: repositório-mãe criado, `server/` e `third_party/syncthing/` registrados como
      submodules, `third_party/syncthing/` pinado em `v2.1.3`, docs vivas escritas.
- [x] 2026-10-27: projeto independente — `filebrowser/` virou `server/` (sem as sobras do
      upstream), `syncthing/` virou `third_party/syncthing/` (cópia fixa), sem submodule nem
      remote `upstream`; créditos no `NOTICE`.
- [x] `design/tokens/tokens.json` e geração CSS/Dart.
- [ ] **Trabalho 100% local por enquanto** — nenhum push é feito pra nenhuma conta GitHub até o
      usuário decidir subir isso pra uma conta própria dele.
- [x] Auditoria de segurança básica do fork: rate limiting de login (2 camadas — IP + conta, com
      backoff exponencial), headers de segurança completos (`X-Content-Type-Options`,
      `X-Frame-Options`, `Referrer-Policy`, `Permissions-Policy`, `frame-ancestors` na CSP
      existente), cookie de auth com `Secure` (além do `SameSite=Strict` que já existia).
- [x] Build do Syncthing a partir da fonte validado de ponta a ponta (`scripts/build-syncthing.sh`,
      binário `v2.1.3` compilado e rodando em `dist/syncthing/linux-amd64/`).
- [ ] Domínio `sync/`, `syncthingmgr/` e `quota/` dentro do fork (Fase 1/2).

**Fase 0 concluída.**

## Fase 1 — status

- [x] Módulo `quota/`: cota por usuário (aplicação, não filesystem), ligado em upload direto,
      `/api/tus`, `copy` via PATCH; só editável por admin; testado (unidade + integração HTTP).
- [x] `syncthingmgr/`: sobe o Syncthing como subprocesso (binário compilado da fonte), fala só via
      REST local (socket unix, API key em runtime via `STGUIAPIKEY`), healthcheck a cada 5s,
      restart automático com backoff exponencial. Validado com o binário real (auth por API key,
      parada limpa, recuperação após `kill -9`).
- [ ] **Nota de escopo**: a trava do marcador `.stfolder` (proteção contra disco externo
      desmontado) foi movida para a Fase 2 — ela protege uma `SyncFolder` específica, que só passa
      a existir quando o domínio `sync/` (CRUD de pastas sincronizadas) for implementado. Não fazia
      sentido implementá-la sem algo para proteger ainda.
- [x] Paleta do produto aplicada em `frontend/src/css/_variables.css` (retinte das variáveis já
      existentes, não um vocabulário novo — ver `docs/decisoes/reskin-web.md`). Validado
      visualmente nos dois temas (dev server + browser) e build de produção passando.
- [x] Destaque de seção atual na sidebar (borda esquerda na cor de marca, não lavagem de cor —
      `.action--current` em `Sidebar.vue`/`base.css`).
- [x] **Entrada "Sincronização" na sidebar** — trazida referência visual real (Nextcloud, subido via
      Docker localmente, `nextcloud-reference` na porta 8081): a sidebar principal do Nextcloud é
      uma lista plana de ícone+texto, sem accordion/rail/drawer. Decisão: seguir esse padrão real
      (mais simples que a especulação original acima) em vez de construir a reestruturação maior —
      só uma entrada nova (`sync`, ícone Material `sync`) no mesmo molde de "Arquivos"/"Configurações"
      já existentes (`Sidebar.vue`). A reestruturação em grupos/accordion/rail fica pra se e quando o
      usuário trouxer um mockup específico pedindo isso — não é mais considerada parte do escopo
      padrão.
- [x] **Botão "New" de destaque no topo da listagem de arquivos** (`components/files/NewButton.vue`,
      referência: `nextcloud-reference` de novo) — dropdown com "New folder"/"New file"/"Upload",
      reaproveitando 100% de componentes já existentes (`ContextMenu.vue`+`Action.vue`, os mesmos
      da listagem, só ancorados embaixo do botão) e a classe `.button` (já é o azul de marca
      retintado, mesma usada em `buttons.new` nas telas de Users/Rules/Share — zero CSS novo pro
      botão). Removidos "New folder"/"New file" da sidebar: agora ela é só navegação, mesma divisão
      de responsabilidade do Nextcloud (menu lateral navega, botão de destaque no conteúdo cria).
      Detalhes da decisão em `docs/decisoes/reskin-web.md`. Validado de ponta a ponta no browser
      real: pasta criada/apagada de verdade pelo botão novo, upload abre o prompt arquivo/pasta,
      clique fora fecha o dropdown, sem erros no console.
- [x] **Lista contínua no modo `list`** (sem separador "Folders"/"Files" entre pastas e arquivos,
      igual ao Nextcloud) — `isListView` novo em `FileListing.vue`, só oculta os dois `<h2>` de
      seção nesse modo específico; `mosaic`/`mosaic gallery` mantêm o cabeçalho, já que ajudam a
      escanear uma grade de ícones grandes sem coluna nenhuma. Mudança de template pura, sem CSS
      novo. Validado no browser real com pasta+arquivo na mesma listagem.
- [x] **Menu "..." por linha** (`ListingItem.vue`, modo `list`) — item que tinha sido deixado de
      lado por maior escopo/risco acabou sendo feito: um botão `more_vert` por linha que reabre o
      MESMO menu de contexto do clique direito (seleciona o item e despacha um evento
      `contextmenu` sintético no próprio `.item`, reaproveitando `ContextMenu.vue`/permissões sem
      estado novo). Dois cuidados por causa da lógica de clique/toque/drag já complexa nesse
      componente: `@click.stop`/`@mousedown.stop`/`@touchstart.stop` no botão pra não disparar
      navegação/seleção/long-press por baixo dele; e um reset de CSS
      (`#listing .item .row-menu i::before { content: none }`) porque `listing-icons.css` estiliza
      QUALQUER `<i>` descendente de `.item` pra desenhar o ícone de pasta/tipo — sem o reset, o
      ícone novo herdava o glyph de pasta colado na frente do "more_vert".
      **Achado de processo, não bug**: ao validar, o clique direito pareceu ter parado de
      funcionar (menu sempre com `top:0;left:0;display:none`) — na real, havia DOIS
      `.context-menu` na página (o do `NewButton.vue` e o real da listagem) e o script de teste
      sempre pegava o primeiro (errado) via `querySelector`. O recurso nunca quebrou; só reforça
      cuidado ao testar telas com mais de um componente do mesmo tipo montado ao mesmo tempo.
      Validado de ponta a ponta no browser real: seleciona o item certo, abre com todas as ações
      (Share/Rename/Copy/Move/Delete/Download/Info), apaga de verdade; clique simples/duplo-clique
      de navegação normal seguem intactos.
- [x] **Painel de detalhes lateral** (`DetailsPanel.vue`, substitui o antigo modal "Info") — pedido
      explícito do usuário depois de eu ter mapeado o painel do Nextcloud como "feature nova, não
      reskin". Escopado ao que o filebrowser realmente suporta (levantamento prévio confirmou):
      aba "File information" (mesmo conteúdo do Info.vue antigo, portado) e aba "Share" (lista/
      cria/apaga link de compartilhamento de verdade, reaproveitando a API que `Share.vue` já usa).
      **Sem abas de Atividades/Versões** — não existem log de atividade nem versionamento de
      arquivo comum no filebrowser (só pastas sincronizadas via Syncthing têm versões, em outro
      domínio); fingir essas abas seria pior que não ter. Estado próprio no `layoutStore`
      (`showDetailsPanel`), fora da pilha de prompts modais, porque o painel deve persistir e
      refletir a seleção atual enquanto o usuário navega, não empilhar/fechar como um modal.
      Reaproveita a estrutura de aninhamento exata que `listing-icons.css` exige
      (`.file-icons > [data-dir/type/ext] > i`) pra herdar cor/glyph do ícone sem CSS novo.
      Validado de ponta a ponta no browser real: metadados corretos, checksum real (MD5 de arquivo
      vazio confirmado), cria/lista/apaga link de compartilhamento de verdade, sem erros no
      console.
- [x] **Retint do chrome web pro visual do app desktop (2026-09-03)**: pedido do usuário depois do
      reskin completo do desktop (estilo ownCloud Desktop) nesta mesma sessão — "consegue redesenhar
      a ui para fica com o visual estilo app desktop?". Decisão: manter a sidebar lateral (não virar
      barra superior como o desktop), só retintar cores/raios/sombras; escopo = chrome principal +
      abas de Configurações + telas de Sync (que já existem desde a Fase 2, herdam o retint via
      `.dashboard`/`.card`/`.button` genéricos, nenhum `.vue` de sync precisou mudar). Uma variável
      nova, `--surfaceContainerLow` (adicionada em `design/build-tokens.mjs`, **não** direto em
      `_variables.css` — esse arquivo é gerado, nunca editado à mão), derivada via `color-mix()` só
      de variáveis já existentes, mesmo precedente do gradiente do `login.css`. Cards/header/sidebar/
      listagem mosaico passam a usar essa superfície tintada plana em vez da elevação Material de 3
      camadas (bate com `cardTheme.elevation: 0` do desktop); `.card.floating` (prompts/modais)
      **mantém** a elevação — papel equivalente a um `Dialog`, que o próprio desktop trata diferente
      de `Card` (só `cardTheme` zera elevation). Abas de Configurações/Sync perdem o wash de fundo
      atrás do item ativo, ficando só com underline + negrito (`_NavTab` do desktop não usa pill).
      Raios: `.button`/`.input` de `0.1em`→`0.25em`, `.card`/mosaico de `2px`/`0.2em`→`0.5em`
      (mapeando pra `radiusSmall=4px`/`radiusLarge=8px` do desktop). Validado nos dois temas no
      browser real contra o Docker local: sidebar/header com fundo sutilmente distinto do conteúdo,
      abas sem wash, cards sem sombra, prompts ainda se destacando sobre o overlay, sem erros no
      console.
- [x] **Correção de contraste em botões + raio nos menus flutuantes (2026-09-03)**: usuário notou,
      testando o retint acima, que o botão "Cancel" dos prompts (`.button--flat.button--grey`) tinha
      texto cinza fixo (`#6f6f6f`, hardcoded) de contraste fraco, e que o menu de clique-direito/menu
      do botão "New" (ambos usam `ContextMenu.vue`/`.context-menu`) ficaram sem o mesmo arredondamento
      do resto do retint. Trocado `#6f6f6f` por `var(--textSecondary)` (o tom de texto de alto
      contraste já usado no app, correto nos dois temas). **Achado à parte, mesma categoria**: o
      "Delete" desses mesmos prompts (`.button--flat.button--red`, cor `--dark-red`) nunca tinha
      variante para tema escuro — `--dark-red` ficava `#8C3323` (tom escurecido pro claro) também no
      escuro, quase ilegível sobre um card escuro. Corrigido adicionando `--dark-red: ${D.alerta}`
      (`#D98F82`, já existente em `tokens.json`, nunca usado) ao bloco `:root.dark` de
      `design/build-tokens.mjs` — mesma lógica do `--dark-blue`, que já tinha variante própria pro
      escuro e o vermelho não. `.context-menu` (`context-menu.css`) e o dropdown mobile (`#dropdown`,
      `mobile.css`) ganharam `border-radius: 0.5em; overflow: hidden`, mesmo raio do resto do chrome.
      Validado nos dois temas no browser real: "Cancel"/"Delete" legíveis em ambos, menus de
      clique-direito e do botão "New" arredondados, sem erros no console.
- [x] **Usuário logado: da sidebar pra um avatar no cabeçalho (2026-09-03)**: o primeiro item da
      sidebar era um botão com o nome do usuário logado (`Sidebar.vue`) levando pra Configurações >
      Perfil — redundante pra admins, que já tem o item "Settings" mais abaixo na mesma sidebar.
      **Achado durante a investigação**: o item "Settings" da sidebar só aparece pra admins
      (`v-if="user.perm.admin"`) — pra qualquer usuário não-admin, aquele botão de username era o
      ÚNICO caminho pela sidebar até Configurações (que tem uma aba "Profile Settings" acessível a
      qualquer usuário logado). Removê-lo sem mais nada quebraria esse acesso pra esses usuários.
      Resolvido preservando a função: o botão saiu da sidebar e virou um círculo com a inicial do
      username (`.user-avatar`, `HeaderBar.vue`) no cabeçalho, ao lado do logo, antes da busca —
      aparece em toda página autenticada (`showLogo`), clicável, mesmo destino de antes
      (`/settings/profile`). Validado criando um usuário não-admin de teste de verdade: sidebar sem
      "Settings", círculo no cabeçalho leva pra Profile Settings normalmente — usuário de teste
      removido ao final. Sem chave i18n nova (aria-label/title usam o próprio username).

- [x] **Tema por usuário na web (2026-10-28)**: o app desktop tinha Idioma e Tema em
      Preferências; a web só tinha Idioma, e o único tema era o global da marca
      (`settings.Branding.Theme`), que só o admin ajusta. Agora Minha conta → Preferências tem
      **Tema** (Automático / Claro / Escuro) ao lado de Idioma, com o mesmo vocabulário do
      desktop. O valor é **do usuário, no servidor** (`users.User.Theme`, `""` = Automático),
      como o idioma — acompanha a pessoa em qualquer navegador — e **vence o tema da
      instância**, que passa a ser a aparência de quem ainda não entrou (a tela de login).
      Quase tudo já existia: a classe `:root.dark`, o `getMediaPreference()` e o `Themes.vue`
      com as três opções. O que faltava era o valor ser de alguém. Decisões no caminho:
      - **O `""` é um valor, não ausência.** No navegador ele é gravado como `"auto"`: ausência
        significa "ninguém entrou aqui", e aí responde o tema da instância. Sem essa distinção,
        quem escolhesse Automático seria pintado com o tema da instância e corrigido depois —
        justamente o piscar que a mudança veio tirar.
      - **A classe é aplicada antes do primeiro quadro**, por um script embutido no
        `public/index.html` que lê o espelho em `localStorage` (`fbs.theme`). Antes a classe só
        entrava no `onMounted` do `App.vue`: quem usa escuro levava um flash branco a cada carga.
      - **O "automático" agora escuta de verdade**: `applyTheme` registra um listener de
        `matchMedia` enquanto a preferência for `""`, então trocar o tema do sistema com a página
        aberta acompanha. Antes era leitura única.
      - `setTheme` fazia `html.className = tema`, **substituindo a lista de classes inteira** —
        passou a `classList.toggle`.
      - As regras puras (resolver preferência → tema, e ler o que foi guardado) ficam em
        `utils/themeRules.ts`, sem imports, testáveis fora do navegador.
      **O achado que só o teste real pegou**: o `PUT /api/users/{id}` respondia **200 e gravava**,
      mas a escolha sumia ao recarregar. O usuário que o frontend recebe não é o `users.User`: é
      o struct curado `userInfo` dentro do JWT (`http/auth.go`), e um campo fora dele é escrito
      pela API e nunca lido de volta. Coberto por `TestTokenCarriesTheUsersTheme`, que falha sem
      a linha que leva o tema no token.
      Validado no navegador real contra o container: trocar entre os três valores muda a página
      na hora (classe, fundo e `color-scheme`), o valor volta do servidor com o espelho local
      apagado, e o console fica sem erros.

## Fase 2 — status (telas web de sincronização)

- [x] **`Sync.vue`** (`frontend/src/views/sync/Sync.vue`, rota `/sync`): wrapper com abas
      "Synced folders"/"Devices", mesmo padrão simples de navegação de `Settings.vue` — precisa da
      classe `.dashboard` envolvendo tudo (nav + `router-view`), já que `#nav`/`.row`/`.card` só
      recebem estilo quando aninhados dentro dela (`css/dashboard.css`); esquecer isso faz a aba
      renderizar como lista com marcadores, sem nenhum destaque visual.
- [x] **`SyncFolders.vue`** (`/sync/folders`): listar, criar (prompt `NewSyncFolder.vue`),
      pausar/retomar, apagar, link pra conflitos/versões por pasta — espelha o que desktop/mobile já
      fazem. Status ao vivo por pasta via `/api/sync/events` (mesmo padrão de WebSocket nativo já
      usado em `api/commands.ts` pro terminal), traduzido pro português com a mesma tabela já usada
      no app desktop.
- [x] **`SyncDevices.vue`** (`/sync/devices`): listar dispositivos pareados, revogar, e
      `PairDevice.vue` (prompt que gera e mostra o código de pareamento em tempo real).
- [x] **`SyncFolderConflicts.vue`**/**`SyncFolderVersions.vue`** (`/sync/folders/:id/conflicts` e
      `/sync/folders/:id/versions`, rotas irmãs de `Sync.vue` — não abas, acessadas por link direto
      na lista de pastas, cada uma com seu próprio `.dashboard` e um botão de voltar): listar/
      resolver conflitos (manter/descartar), listar/restaurar versões antigas.
- [x] **Opções reais do Syncthing expostas ao usuário** (pedido explícito) — retenção de versões
      (`VersionsToKeep`, antes fixa em 5 pra toda pasta) e padrões de ignorar (`.stignore`), ambas
      já suportadas pelo Syncthing em si, só faltava expor. Backend: `SetVersionsToKeep`/
      `ListIgnorePatterns`/`SetIgnorePatterns` em `sync/service.go`, `PUT .../versioning` e
      `GET/PUT .../ignores` em `http/sync_handlers.go` — ignores não são duplicados em storage
      próprio (proxy direto pro `/rest/db/ignores` do Syncthing, que já é a fonte de verdade).
      `EnsureVersioning` (catch-up de startup, Fase 5) ajustado pra reaplicar o `VersionsToKeep` de
      CADA pasta em vez de um valor fixo global — do jeito antigo, todo restart do backend
      silenciosamente reverteria a customização do usuário de volta pro default. Frontend: campo
      "Old versions to keep" no formulário de criar pasta, e uma tela nova `SyncFolderSettings.vue`
      (`/sync/folders/:id/settings`, mesmo padrão de rota irmã) pra editar os dois depois de
      criada. 4 novos testes de regressão contra o Syncthing real (não só round-trip da própria
      API). Validado de ponta a ponta no browser: cria com retenção customizada, edita, recarrega
      a página e confirma que persistiu de verdade no backend.
- [x] **Prompt genérico de confirmação** (`ConfirmAction.vue`, registrado como `confirmAction`):
      generalizado a partir do que seria um `DeleteSyncFolder.vue` fixo — recebe `message` já
      traduzida via `props`, reaproveitado tanto pra apagar pasta quanto revogar dispositivo. Evita
      duplicar quase o mesmo componente pra cada ação destrutiva nova.
      **Descoberta de bug próprio, corrigida na hora**: a primeira versão da confirmação de apagar
      pasta usava `window.confirm()` — trava a aba inteira em automação de browser
      (`Input.dispatchMouseEvent` trava, nem F5/Enter recuperam, só fechar a aba resolve) e é
      visualmente inconsistente com o resto do app. Nunca usar `window.confirm`/`alert`/`prompt`
      neste frontend, sempre o sistema de prompts existente (`layoutStore.showHover`).
      **Validado de ponta a ponta no browser real, tudo com dados reais (não mocado)**: pasta
      criada/pausada/retomada/apagada; status ao vivo mudando de verdade durante uma edição real
      (`idle`→`scanning`→`idle`); código de pareamento gerado de verdade; conflito real resolvido
      (arquivo de conflito renomeado por cima do original, confirmado no filesystem); versão antiga
      restaurada de verdade (conteúdo do arquivo revertido, confirmado no filesystem); sobrevive a
      F5 sem erro no console.
- **Revisão de código pós-implementação (8 achados, 6 corrigidos)**:
  - `sync/service.go`: `ResolveConflict` validava o nome do arquivo de conflito com um substring
    check frouxo mas usava uma regex mais estrita pra extrair o nome original — um arquivo que só
    continha `.sync-conflict-` sem bater no formato real do Syncthing passava na validação e o
    rename virava um no-op silencioso, reportando sucesso sem fazer nada. Corrigido pra usar a
    mesma regex nos dois lugares, com testes de regressão.
  - `sync/events.go`: `EventBroker.run` não resetava o cursor `since` após um erro no long-poll —
    um restart do Syncthing reinicia o contador de IDs de evento, então sem o reset o feed de
    eventos ficaria starved até o backend inteiro reiniciar.
  - `http/sync_handlers.go`: o WebSocket de `/api/sync/events` não tinha read deadline nem
    ping/pong — uma conexão morta sem FIN/RST limpo vazava a goroutine e o canal inscrito no
    `EventBroker` pro resto da vida do processo.
  - `frontend/src/api/syncEvents.ts`: `watchSyncEvents` não tratava `onerror`/`onclose` nem
    reconectava, e um `JSON.parse` malformado derrubava o listener inteiro. Corrigido com
    reconexão de delay fixo (mesmo padrão do `SyncEventsClient` do app desktop) e parse isolado
    por mensagem.
  - `frontend/src/views/sync/SyncFolders.vue`: mapas locais de tradução de modo/estado eram
    hardcoded em português, ignorando as chaves i18n reais já usadas por `NewSyncFolder.vue` —
    quebrava a localização em inglês. Trocado pra usar `t(...)`.
  - `frontend/src/views/sync/SyncFolders.vue`: `togglePaused` não limpava o status ao vivo da
    pasta ao pausar, deixando uma pasta pausada exibir um estado obsoleto (ex.: "sincronizando")
    indefinidamente.
  - **Antes deferidos, agora corrigidos**: o mapa de posse (`owned`) do WebSocket de eventos em
    `http/sync_handlers.go` era calculado uma vez na conexão e não se atualizava se uma pasta
    fosse criada na mesma sessão (só pegava efeito após reconectar) — extraído pra
    `syncOwnedFolderSet` e reaplicado a cada ping (mesma cadência de 45s já existente), com teste
    de regressão. O laço de pareamento em `sync/service.go` (`PairDevice`/`shareFolderWithDevice`)
    era sequencial e bloqueante por pasta — cada uma é um sub-recurso de config do Syncthing
    independente, então paralelizado com `errgroup.WithContext`; teste existente ganhou uma
    segunda pasta pra exercitar o caminho concorrente de verdade, passa com `-race`.
- [x] **Bug real no botão "New" da listagem de arquivos, reportado pelo usuário**: um clique
      rápido pra fechar o menu (clicando de novo no próprio botão que o abriu) tinha ~50% de
      chance de não fechar — o botão precisava de dois cliques em vez de um. Causa: o listener
      "fecha ao clicar em qualquer lugar do documento" do `ContextMenu.vue` (`watch(() =>
      props.show, ...)`) é adicionado/removido com um microtask de atraso; um reclique rápido no
      próprio botão trigger podia cair enquanto o listener do ciclo anterior ainda estava ativo,
      causando um duplo-toggle silencioso no mesmo evento de clique. Corrigido com `@click.stop`
      no botão trigger (`NewButton.vue`), pra o próprio clique dele nunca borbulhar até o
      `document`. **Lição de metodologia de teste**: `element.click()` via JS **não** reproduz
      esse bug de timing (não segue a mesma ordem de microtask de um clique real) — todo teste
      automatizado anterior nesta sessão que usava `.click()` mascarou esse bug real; a partir de
      agora, interações de toggle/timing sensível são validadas só com clique real
      (`computer.left_click`), nunca `element.click()`.
- [x] **Auditoria das opções do Syncthing ainda não expostas na UI** (pedido explícito do
      usuário) — revisão de todo campo de configuração de pasta do Syncthing contra o que já
      existia exposto (`versionsToKeep`, `.stignore`). Resultado: `fsWatcherEnabled` (detecção de
      mudança em tempo real) já vinha `true` por padrão, sem gap; `minDiskFree` e `order` (ordem
      de pull) julgados nicho demais pra valer a pena; `maxConflicts` (quantas cópias
      `.sync-conflict-*` manter por arquivo) e `ignoreDelete` (nunca propagar exclusão vinda de
      outro dispositivo) tinham valor real pro produto — implementados end-to-end (ver commit
      `feat(sync): expõe maxConflicts e ignoreDelete por pasta sincronizada`). `maxConflicts=0` é
      um valor válido e intencional ("nenhuma cópia de conflito, a mais nova sempre vence") — ao
      contrário de `versionsToKeep`, nunca é normalizado numa edição explícita via
      `SetFolderSettings`, só recebe o default (10) na criação se vier `<= 0`. Validado de ponta a
      ponta no browser real (cliques reais): pasta criada com `maxConflicts=2`+`ignoreDelete=true`
      confirmados na config real do Syncthing via socket unix; editada pra `maxConflicts=0`+
      `ignoreDelete=false`, persistência confirmada após F5 e na config real do Syncthing.
- [x] **Pergunta de arquitetura respondida por leitura de código, não suposição**: sincronização
      segue o modelo cliente-servidor (hub-and-spoke) igual Nextcloud, não uma malha P2P nativa do
      Syncthing entre os dispositivos do mesmo usuário — já era assim desde a Fase 4, só não
      estava documentado explicitamente. Detalhe completo em
      `docs/decisoes/fork-e-sync.md#topologia-de-sincronização-hub-and-spoke-servidor-no-centro-não-malha-p2p-nativa-do-syncthing`.

## Instância local de teste (Docker)

Para testar o estado atual o host só precisa do Docker: o `Dockerfile` da raiz compila o frontend,
o backend e o Syncthing (com os patches de `patches/syncthing/`) dentro da imagem, com as versões
fixadas. Nada é compilado na máquina.

```bash
docker compose up -d --build     # da raiz do projeto; a primeira vez leva ~3 min
docker compose logs -f
```

- URL: http://localhost:8880
- Login: usuário `admin`, com a senha da instância local de teste (fora do repositório; ver
  `FB_TEST_PASSWORD`). Numa instância nova o próprio filebrowser gera uma senha aleatória para o
  `admin` no primeiro boot e a imprime no log (`docker compose logs`).
- Funciona hoje: login, navegação/upload/download de arquivos, cota por usuário (com tela em
  Administração → Usuários, campo em GiB), paleta/tema retintados, sincronização completa
  (pastas, conflitos, versionamento, eventos em tempo real — Fase 2 + 5).
- O reskin estilo Nextcloud está **encerrado, não adiado**: o produto tem visual próprio, e web
  e desktop estão prontos.
- **Nota de build**: os dois binários são compilados com `CGO_ENABLED=0`, e isso é obrigatório — a
  imagem final é `busybox`/musl (sem glibc), e um binário dinâmico falha dentro do container com
  `exec: no such file or directory`, sintoma enganoso que parece binário ausente mas não é (ver
  CLAUDE.md). Como bônus, no Syncthing essa flag troca o driver SQLite por um em Go puro, sem
  exigir toolchain C nenhuma. Ambas as compilações acontecem em estágios próprios do `Dockerfile`.
- Os caminhos internos (`FB_SYNCTHING_BINARY`, `FB_SYNCTHING_HOME`, `FB_APPS_DIR`,
  `FB_BACKUP_DIR`) são fixados no `Dockerfile`, não no `compose.yaml`: são o desenho da imagem, não
  configuração de quem faz o deploy. O compose só diz qual pasta do host cai em cada caminho, e a
  única variável que vale ajustar por instalação é o `TZ`.
- Para recriar do zero: `docker compose down` e apagar o conteúdo de `./data` — os dados são pastas
  comuns ali, não volumes do Docker, então `down -v` não remove nada.
