# Caminho até o lançamento: Android, Windows e produção

## Context

O produto está completo em funcionalidade. O que falta para lançar não é recurso novo — é
paridade entre as três telas, uma passagem pela máquina Windows e o endurecimento do servidor
para ficar exposto na internet. Este plano organiza isso na ordem em que as coisas podem ser
feitas, e responde quatro perguntas que motivaram ele.

**Decisões já tomadas**: produção = **exposta na internet, com domínio**; o Android ganha
**idioma e tema** para ficar igual a desktop e web; HTTPS é a última coisa antes de produção; e
o usuário vai **enviar uma lista própria** das correções de interface da web e do app — ela é
uma entrada deste plano, não algo a adivinhar aqui.

**O reskin estilo Nextcloud está encerrado, não adiado**: o produto tem visual próprio e bom, e
web e desktop estão prontos. O que falta de visual é **só no mobile**. O `docs/roadmap.md:993`
ainda diz "Não funciona ainda: reskin visual mais próximo do Nextcloud (adiado…)" — essa linha
sai.

### As quatro perguntas, respondidas

**1. Web e app Linux podem ser considerados concluídos?** **Sim.** O app Linux está em 0.3.7,
empacotado, publicado e testado de verdade (AppImage executado, Syncthing subindo, conexão com o
servidor). A web ganhou o tema por usuário ontem e está com a suíte verde. A única coisa que
ainda pode chegar é a sua lista de correções.

Duas ressalvas minhas que eu levantei e **estavam erradas**, conferidas no código: a cota por
usuário **tem** tela, em Administração → Usuários, com campo em GiB
(`server/frontend/src/components/settings/UserForm.vue:34-46,135-143`) — eu tinha repetido
`docs/roadmap.md:991`, que está desatualizado. E o reskin não é pendência, é assunto encerrado
(ver acima). As duas linhas do roadmap entram na faxina da Fase 1.2.

**2. O app Windows precisa da atualização de tema e idioma?** **Não — o código já está lá.** A
feature é Dart compartilhado em `lib/`, sem um único `Platform.isWindows`: o commit que a trouxe
(`f302f43`) não tocou em nada sob `windows/` nem no `package-windows.ps1`. O que está velho é o
**instalador publicado**: `dist/apps/File-Browser-Sync-0.3.6-setup.exe` é anterior à feature.
Quem tem esse `.exe` não vê Idioma/Tema porque está rodando um binário de antes, não porque
falte código. Basta compilar o 0.3.7 lá — a versão é lida do `pubspec.yaml`
(`scripts/package-windows.ps1:23-25`), não há número fixado à mão em lugar nenhum.

**3. Android: faltam testes no emulador e refino de interface?** Sim, e mais do que isso. O app
**não tem nenhuma infraestrutura de idioma** (73+ literais em português espalhados por 11
arquivos), **não tem store de preferências** e **não tem tela de Conta/Preferências** — são 4
telas (`/login`, `/arquivos`, `/sincronizacao`, `/lixeira`). O tema hoje segue o sistema por
acidente feliz: `main.dart:48-49` define `theme`/`darkTheme` e omite `themeMode`, então o Flutter
usa `ThemeMode.system`. Igualar os três significa criar as três peças que faltam.

**4. O que falta para produção, além do HTTPS?** Dez itens, nenhum deles de funcionalidade. Os
que quebram primeiro numa instância exposta estão na Fase 3.

---

## Fase 1 — Aqui, nesta máquina (Linux)

### 1.1 Idioma e tema no Android

Espelhar exatamente a máquina que o desktop já usa e que está provada — não inventar um segundo
jeito de fazer a mesma coisa:

- **Store de preferências**: `apps/apps/mobile/lib/src/preferences/`, copiando a forma de
  `apps/apps/desktop/lib/src/preferences/app_preferences.dart` (JSON em
  `getApplicationSupportDirectory()`, campos `themeMode`/`language`, escrita atômica por
  `rename`) e `preferences_provider.dart`. É código portável: o desktop não tem nada de
  específico de plataforma ali.
- **l10n**: `lib/l10n/parts/<área>_{pt,en}.json` como fonte, `merge_parts.py` + `flutter gen-l10n`,
  e o acesso duplo `context.l10n` / `appStrings` de
  `apps/apps/desktop/lib/src/l10n/l10n.dart`. Os `.arb` e o Dart gerado ficam versionados, como
  no desktop, para o build não depender de Python.
  São ~130 strings, em `lib/src/screens/{login,file_browser,sync_folders,trash}_screen.dart`,
  `lib/src/widgets/{sync_status_icon,update_banner}.dart`,
  `lib/src/sync/{photo_sync_engine,polling_sync_engine,storage_access,sync_failure_notice}.dart`
  e `lib/src/session/session_provider.dart`. As de fora de widget (motores de sync, notificação)
  usam `appStrings`, como o desktop já faz.
- **`LvCopyLanguage`**: `apps/packages/lv_api_client/lib/src/copy_language.dart` já serve pt/en e
  hoje só o desktop troca. O Android passa a trocar junto, no mesmo ponto em que aplica o idioma.
- **Tela de Preferências**: uma quinta rota em `lib/src/router.dart`, alcançada por um ícone na
  barra superior da Sincronização. Só Idioma e Tema — nada de inventar opções que o app não tem.
  `main.dart` passa a ler as preferências antes do primeiro quadro e a definir `themeMode`.
- **Testes**: espelhar `apps/apps/desktop/test/app_locale_test.dart` e os casos novos de
  `app_preferences_test.dart`, mais `test/support/l10n.dart` para os testes de widget.

**Cuidado conhecido**: a Atividade do desktop guarda a frase pronta, então entradas antigas ficam
no idioma em que foram gravadas. O Android tem o mesmo padrão em `sync_state_store.dart` — vale
conferir e documentar a mesma limitação, não tentar reescrever histórico.

### 1.2 Visual do mobile, sua lista de correções, e duas linhas velhas no roadmap

**O visual que falta é só o do Android.**

Eu tinha dito que ele destoa por não usar o `lv_ui` compartilhado. **Isso está errado, e conferi
o código**: o tema já é o mesmo desde 2026-10-22. O `AppTheme` do desktop
(`apps/desktop/lib/src/theme/app_theme.dart`) é um **repasse puro** — `light()` e `dark()`
devolvem `LvTheme.light()`/`LvTheme.dark()`, exatamente o que o `apps/mobile/lib/main.dart:48-49`
já usa. Não há divergência nenhuma de design system. Eu repeti a frase do `CLAUDE.md` que
descreve o problema **antes** de ele ser corrigido.

E o `lv_ui` hoje tem **só o tema**: `lv_theme.dart` e `lv_tokens.g.dart`, nenhum widget. Então
"usar o lv_ui para padronizar" não é adotar algo pronto — é decidir o que promover para lá.

Os três widgets de mesmo nome nos dois apps não são três duplicatas:

| widget | desktop × mobile | o que é |
|---|---|---|
| `fbsync_app_bar.dart` | 68 × 83 linhas, 36 de diff | **Duplicata de verdade.** O próprio arquivo do mobile diz ser "o mesmo do desktop". Candidato direto. |
| `update_banner.dart` | 118 × 124 linhas, 208 de diff | A **aparência** é a mesma; a lógica não (APK via `open_filex` × AppImage/deb/exe). Compartilhar só a casca visual. |
| `sync_status_icon.dart` | 225 × 114 linhas, 238 de diff | **Falsa duplicata.** O desktop traduz estados reais do Syncthing (`scanning`/`syncing`/`idle`/`error`); o mobile traduz o `SyncFolderState` do próprio polling (pausada / disco ausente / nunca sincronizou / falhou / em dia). Domínios diferentes com o mesmo nome. Juntar seria forçar dois modelos num widget só. **Deixar como está.** |

**A inconsistência real é dentro do próprio Android**, e é essa que aparece na tela: há **três
variações privadas** da mesma ideia — `_EmptyMessage` (`sync_folders_screen.dart:619`),
`_Message` (`file_browser_screen.dart:287`) e `_ReopenFailed` (`login_screen.dart:302`) — onde o
desktop resolve tudo com um `PanelMessage` (`widgets/content_panel.dart:42`). São telas vazias e
de erro com espaçamento, ícone e tipografia diferentes entre si, no mesmo app.

Proposta, na ordem do que rende mais por esforço:

1. **Promover ao `lv_ui` duas peças pequenas e puramente visuais**: um `LvMessagePanel` (a partir
   do `PanelMessage`, que já é só `Theme.of(context)` + ícone + texto + ação — basta receber o
   rótulo de "Detalhes" por parâmetro em vez de ler o l10n do desktop) e o `LvAppBar` (a partir
   do `fbsync_app_bar`). São os dois casos em que os apps querem mesmo a mesma coisa.
2. **Trocar as três variações do Android** pelo `LvMessagePanel`. É aqui que o app para de
   parecer costurado.
3. **Não mexer** no `sync_status_icon` nem na lógica do `update_banner`.

**Feito em 2026-11-06, e menor do que isto** — o levantamento acima envelheceu:

- O `_EmptyMessage` do `sync_folders_screen.dart` já não existia. As variações de verdade eram
  o `_Message` do `server_files_screen.dart` e **dois blocos escritos à mão** no
  `trash_screen.dart`. Os três viraram `widgets/message_panel.dart` (`MessagePanel`).
- **O `LvAppBar` não foi feito, de propósito**: o `fbsync_app_bar.dart` do mobile já traz a
  decisão escrita no próprio arquivo — *"Duplicated rather than shared through lv_ui: each app
  has its own widget tree and this is small"*. São 68 × 85 linhas em dois binários separados;
  compartilhar custa mais do que rende.
- Pela mesma razão o `MessagePanel` ficou **no app**, não no `lv_ui`: a inconsistência era
  dentro do Android, e o desktop já tem o `PanelMessage` dele.

Como a Fase 1.1 já vai abrir essas mesmas telas para extrair as strings, as duas coisas andam
juntas: mesmo arquivo, mesma passada.

**Sua lista de correções** entra aqui quando chegar. Sem ela o escopo é zero — não parto de uma
lista inventada.

**Faxina de duas linhas erradas** em `docs/roadmap.md:991-994`: a cota tem tela de configuração
(deixou de ser só CLI/API) e o reskin Nextcloud não está adiado, está encerrado. Junto, decidir o
que sobra dos itens de acessibilidade de média/baixa prioridade da Parte 2 de
`docs/revisao-2026-09.md` — a seção "Reconciliação" de lá já diz quais ainda são verdade.

### 1.3 Endurecimento do servidor que não depende do domínio

Três coisas que dá para fazer e testar aqui mesmo:

- **Limite de log no `compose.yaml`** (`logging:` com `max-size`/`max-file`). ✅ Feito em
  2026-11-06 (5 × 10 MB). **Correção do que estava escrito aqui**: eu disse "sem limite", e
  nesta máquina não era verdade — o `/etc/docker/daemon.json` do host já impõe 3 × 200 MB. O
  limite no compose continua valendo a pena porque passa a ser do deploy, e não de quem
  configurou o host; a razão de querer rotação é que o log do primeiro boot tem a senha do
  admin em claro (`server/cmd/root.go` a imprime). O `lumberjack` que está no `go.mod` **nunca
  roda** nesta configuração: `setupLog` (`server/cmd/root.go:532-549`) só o aciona quando `log` é
  um caminho de arquivo, e em produção o valor é `"stdout"`.
- **Backup dos arquivos dos usuários.** `server/backup/backup.go:4-6` é explícito: o backup
  automático cobre o banco, a identidade do Syncthing e o `settings.json` — **não** o `/srv`.
  Hoje não existe cópia nenhuma dos dados dos usuários. Decidir o mecanismo (snapshot do disco,
  rsync para outro disco, ou aceitar conscientemente) e escrever no README.
- **Senha do admin.** Confirmei que a armadilha ainda está no código:
  `server/cmd/root.go:644-646` é um `else` que **não chama `ValidateAndHashPwd`** — um
  `FB_PASSWORD` em texto puro vira o "hash" guardado e o login nunca funciona, sem erro em log
  nenhum. Para a instância de produção, decidir a senha antes do primeiro boot e documentar isso
  no `compose.yaml`, que hoje não menciona `FB_USERNAME`/`FB_PASSWORD` em lugar nenhum.

---

## Fase 2 — Na máquina Windows

Você já disse que o Android em emulador vai junto desta viagem.

### 2.1 Gerar e publicar o 0.3.7

```powershell
powershell -File scripts\build-syncthing.ps1    # syncthing.exe num container Go
powershell -File scripts\package-windows.ps1    # instalador em dist\
```
Depois `scripts/publish-apps.sh` **na máquina Windows**. **Nunca rodá-lo aqui no Linux para
isso**: ele faz `rm -f "$out"/*.exe` (`scripts/publish-apps.sh:32`) e não repõe, deixando a
página Dispositivos sem nenhuma opção de Windows — foi o que aconteceu no 0.3.7 e o 0.3.6 teve
de ser recolocado à mão.

Antes, no clone de lá: `git config core.fileMode false`, ou todos os `scripts/*.sh` aparecem
modificados e commitar tira o `+x` deles no Linux.

### 2.2 Rodar a suíte lá — é a única forma

Dois testes têm `@TestOn('windows')` e **nunca rodaram**: `test/windows_autostart_test.dart`
(escreve e lê o `HKCU\...\Run` de verdade, e o acerto `installerChoice` com o instalador) e
`test/windows_file_association_test.dart` (ProgID do `.fbsync`, incluindo a descrição sem acento
por causa da codepage do `reg query`). Também validam de verdade ali as expectativas por
plataforma de `test/open_path_test.dart:41` e `test/on_demand_test.dart:49`.

E as mecânicas do runner (instância única, `--background`, `--quit`, duplo clique em marcador,
fim de sessão do Windows) não têm teste nenhum — são C++ e só se conferem com o binário
instalado, como na rodada de 2026-10-26.

### 2.3 Android no emulador

As duas features de 2026-10-28 passam nos testes e o APK compila, mas **nunca rodaram num
aparelho**:
- **Vídeos no backup da galeria**: o caminho `originFile` + envio em fluxo + `READ_MEDIA_VIDEO`
  só se prova com MediaStore real. A permissão é nova no manifesto — quem já tem o app instalado
  não a recebe sozinho.
- **Notificação de falha**: três falhas seguidas (~45 min). Para não esperar, trocar
  temporariamente o `PeriodicWorkRequest` por um `OneTimeWorkRequest` — `adb shell cmd
  jobscheduler run -f` **não** força o periódico (o `WorkerWrapper` recusa com "being executed
  before schedule").

Mais o idioma/tema da Fase 1.1, se já estiver pronto.

### 2.4 Decisão de paridade de idioma no Windows

Dois textos do Windows são português fixo, hoje por decisão registrada: o instalador Inno Setup
(`apps/apps/desktop/windows/installer/file-browser-sync.iss:74`, que só declara
`brazilianportuguese`) e `::ShutdownBlockReasonCreate(hwnd, L"Parando a sincronização…")`
(`windows/runner/flutter_window.cpp:104`). O Linux **ganhou** `Name[en]` no `.desktop` na mesma
rodada. Como você decidiu igualar os três apps no idioma, vale reabrir: são os dois únicos
lugares que faltam.

**Não mexer** na descrição do tipo `.fbsync`
(`lib/src/desktop/placeholder_opener.dart:94`): ela é comparada com `reg query` a cada início, e
`reg query` devolve na codepage OEM do console — traduzi-la faria o app reescrever o registro e
disparar `SHChangeNotify` a cada troca de idioma.

Ao editar o `.iss`, três acoplamentos não podem quebrar: o valor `StartWithWindows`
(`.iss:88-89` ↔ `lib/src/autostart/windows_autostart.dart:21`), o mutex de instância única
(`.iss:66,146` ↔ `windows/runner/single_instance.h`) e o AUMID (`.iss:29` ↔
`windows/runner/main.cpp:97`).

---

## Fase 3 — Produção (exposta na internet)

Em ordem do que quebra primeiro. O HTTPS fica por último, como você definiu — mas três dos itens
abaixo **precisam ser feitos junto com ele**, não depois.

1. **Publicar a porta só em `127.0.0.1`** — `compose.yaml:31` é `"8880:80"` sem IP de bind, então
   o Docker publica em `0.0.0.0` **e fura o UFW do host**. Com proxy reverso, o certo é
   `127.0.0.1:8880:80` ou rede compartilhada com o proxy (o próprio comentário em
   `compose.yaml:28-30` descreve isso, mas o arquivo não faz).
2. **`FB_TRUSTED_PROXIES`** (`compose.yaml:64`, hoje comentado; default vazio em
   `server/cmd/root.go:122`). Sem ele, atrás de proxy **todo visitante vira o IP do proxy** —
   e isso degrada **quatro** limitadores de uma vez, não só o login: senha de compartilhamento,
   código de pareamento e `/api/signup` usam o mesmo `clientIP`
   (`server/http/ratelimit.go:210-239`). Cinco erros de qualquer pessoa trancam todo mundo. A
   camada por usuário continua valendo, então não vira brute-force livre — vira indisponibilidade
   e auditoria com o IP errado.
3. **`X-Forwarded-Proto: https` no proxy** — é o que faz o cookie de sessão receber `Secure`
   (`server/http/auth.go:129`). Caddy e Traefik mandam por padrão; Nginx e NPM exigem
   `proxy_set_header`. Sem ele, mesmo com HTTPS na frente o cookie sai sem `Secure`.
4. **HSTS** — não existe no repositório; some com os headers em `server/http/headers.go:6-12`.
   Resolver no proxy, junto do HTTPS.
5. **Portas 22000 TCP/UDP do Syncthing** (`compose.yaml:37-38`, comentadas). Isto não é
   cosmético: sem elas nenhum aparelho conecta direto e **todo byte de sincronização passa por
   relay público de terceiro**. Publicar, ou aceitar o relay conscientemente.
6. **Log de acesso** — hoje só requisições com status ≥400 deixam rastro
   (`server/http/data.go:130-133`). Login bem-sucedido, download e upload não registram nada.
   Numa instância exposta isso inviabiliza investigar incidente e alimentar fail2ban. A auditoria
   de `server/sync/audit.go` cobre só o domínio sync.
7. **Imagem publicada em vez de `build: .`** (`compose.yaml:24-25`) — hoje cada deploy recompila
   tudo no servidor (~3 min). `scripts/publish-image.sh` já existe.
8. **Alerta quando o backup falha** e **healthcheck que note o Syncthing morto** — os dois falham
   em silêncio hoje (`server/backup/backup.go:123-129` só loga; o healthcheck do `Dockerfile:112`
   checa só o HTTP, então um Syncthing morto deixa o contêiner "healthy").
9. **Endurecer o contêiner** — `security_opt: no-new-privileges`, `cap_drop`, limites de CPU e
   memória. A base já é boa: UID 1000 não-root, binários estáticos, API do Syncthing em socket
   unix.
10. **Backup da keystore Android** (`apps/apps/mobile/android/levia-release.jks` e a senha em
    `key.properties`) — só existem nesta máquina. Perdê-la depois de publicar no Play Store
    impede atualizar o app com a mesma identidade. Não é o servidor, mas é o risco irrecuperável
    da lista.

Fora da lista, duas decisões suas que seguem em aberto e valem fechar antes do lançamento: o
**autor dos commits** (os 13 estão com autor temporário, e nada foi publicado, então o histórico
ainda pode ser reescrito) e **se isto sobe para alguma conta GitHub**
(`docs/roadmap.md:700-701`).

---

## Verificação

**Fase 1.1 (Android)**: `flutter analyze` e `flutter test` limpos em `apps/apps/mobile`; teste de
locale espelhando o do desktop; APK de release compilando. A prova real — trocar idioma e tema
num aparelho — fica na Fase 2.3.

**Fase 1.3 (servidor)**: `docker compose up -d --build` e `docker inspect` confirmando o driver de
log com limite; um boot do zero num `./data` vazio confirmando o caminho da senha do admin.

**Fase 2**: a suíte do desktop rodando **no Windows** (é o único lugar onde os dois
`@TestOn('windows')` executam); o instalador 0.3.7 instalado e aberto de verdade, com os atalhos
do Menu Iniciar abrindo e encerrando app e Syncthing; `dist/apps` com os quatro instaladores em
0.3.7 e a página Dispositivos oferecendo os quatro.

**Fase 3**: de fora da rede local, pelo domínio — login por HTTPS, cookie com `Secure` (conferir
no navegador), um aparelho pareando e sincronizando **sem relay** (o log do Syncthing diz
`connection.type=tcp-client` e não `relay`), e `docker compose logs` com rotação ativa.
