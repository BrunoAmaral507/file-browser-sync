# App desktop no Windows

## Contexto
O app desktop Flutter (`apps/apps/desktop`) sempre se descreveu como "Windows/Linux", mas só a
plataforma Linux existia: não havia `apps/apps/desktop/windows/`, e o `.metadata` registrava
apenas `linux`. A dívida estava declarada e sempre pelo mesmo motivo — não havia máquina Windows
(`docs/roadmap.md:61`, `:441`, `:444`, `:541`; achados #24/#30 de `docs/revisao-2026-09.md`).
Em 2026-10-26 o trabalho passou a acontecer numa máquina Windows 11, e o usuário pediu o app
Windows **igual ao do Linux**.

Tudo que valia no Linux estava amarrado a DBus/XDG: instância única por GApplication, bandeja via
StatusNotifierItem, notificações por `notify-send`, autostart em `~/.config/autostart`,
`xdg-open`/`gdbus` espalhados, e `pkill -P` para não deixar o Syncthing órfão.

## Decisão
- **Paridade de comportamento, não de mecanismo.** O protocolo Dart↔nativo (`WindowChannel`,
  canal `fbsync/window`: 8 métodos + 5 eventos) ficou **intacto**, e o runner Win32
  (`windows/runner/single_instance.*`, `window_bridge.*`, `shell_ops.*`) implementa o mesmo
  contrato do `linux/runner/my_application.cc`. Nenhuma tela sabe em que sistema está.
- **Instância única**: mutex nomeado `Local\io.github.brunoamaral507.filebrowsersync.single-instance` + uma janela
  *message-only* de classe própria (`FileBrowserSyncIpc`) que recebe `WM_COPYDATA` com o motivo do
  lançamento (ativar / abrir arquivos / sair). Um lançamento novo reativa quem está rodando e sai.
- **Fim de sessão do Windows no lugar do SIGTERM** (que não existe lá): `WM_QUERYENDSESSION`
  dispara o mesmo evento `quitRequested` da bandeja e do `--quit`, com
  `ShutdownBlockReasonCreate` enquanto o Syncthing para. Fecha os achados #24/#30.
- **Parar o Syncthing**: `POST /rest/system/shutdown` pela própria API REST local que o motor já
  usa, nos **dois** sistemas, e um `kill` só como último recurso. Era `taskkill /T /F` (no lugar
  do `pkill -P`) porque o `serve` punha a instância real como filha de um monitor e o `kill`
  acertava só o monitor; **desde 2026-11-03 o motor passa `STMONITORED=yes` e o Syncthing roda
  como um processo só**, então o `kill` simples basta nos dois sistemas.
- **Autostart**: valor `FileBrowserSync` em `HKCU\…\CurrentVersion\Run` = `"<exe>" --background`,
  via `reg.exe`. `Autostart` (`lib/src/autostart/autostart.dart`) é o único lugar que escolhe
  entre esse e o `.desktop` do Linux.
- **Notificações**: toast WinRT via `flutter_local_notifications_windows`, atrás de
  `NotificationBackend` — `DesktopNotifier` continua com a mesma API, e os três fluxos com botão
  ("Atualizar", "Ver na web"/"Sincronizar", "Abrir Lixeira") não mudaram.
- **Bandeja**: o mesmo `tray_manager` do Linux (os *native assets* do `cnativeapi` compilam com
  MSVC — verificado). No Windows a área de notificação sempre existe, então o X esconde a janela
  sem a pergunta que o GNOME sem extensão obriga.
- **Abrir/mostrar caminho**: um helper só (`desktop/open_path.dart`, `openPath`/`revealPath`), com
  `ShellExecuteW` e `SHOpenFolderAndSelectItems` no runner, no lugar de 7 `xdg-open` e 2 `gdbus`
  espalhados pelas telas.
- **Arquivos sob demanda**: o mesmo marcador `.fbsync`, com a associação registrada em
  `HKCU\Software\Classes` (ProgID `FileBrowserSync.Placeholder`) + `SHChangeNotify`.
- **Instalador `.exe` (Inno Setup 6), por usuário** (`PrivilegesRequired=lowest`, em
  `%LOCALAPPDATA%\Programs`), gerado por `scripts/package-windows.ps1`. `installKind` passa a ser
  `exe` no Windows e a atualização roda o instalador em silêncio: o app para o Syncthing, sai, e o
  instalador o reabre na versão nova.
- **Opções do instalador**: "Iniciar o File Browser Sync quando eu entrar no Windows" (marcada por
  padrão, **só na primeira instalação**), "Criar um atalho na área de trabalho" (desmarcada) e
  "Abrir o File Browser Sync agora" na última página. **Instalar com o app aberto pergunta** se
  pode fechá-lo ("Fechar agora para continuar a instalação?") e, com um sim, encerra pelo caminho
  limpo do próprio app (`--quit`, que para o Syncthing antes de sair) — em vez de mandar a pessoa
  ir fechar e rodar o instalador de novo. Numa instalação **silenciosa** (a atualização automática)
  não há ninguém para responder: fecha direto. Desinstalar pergunta se deve apagar também a
  configuração deste computador, com **não** como resposta padrão.
- **A escolha do autostart é um acerto entre instalador e app**: o instalador só **grava a
  resposta** (`HKCU\Software\File Browser Sync` → `StartWithWindows`, DWORD, nos dois casos), e
  quem aplica é o app no primeiro login (`applyDefaultAutostart`). Numa **atualização** a caixa não
  é oferecida nem regravada.
- **`syncthing.exe`** sai do mesmo `scripts/build-syncthing.sh` (que já aceitava `windows amd64`)
  rodado dentro de um container Go por `scripts/build-syncthing.ps1` — sem Go no host.

## Por quê
- **O protocolo congelado** é o que torna o port barato e seguro: o Dart do desktop estava testado
  e em uso; reimplementar só o lado nativo evitou mexer em telas, estado e fluxos já validados.
- **Instalação por usuário** é o que permite atualização automática **sem UAC**. Com instalação
  para todos os usuários, cada atualização pediria elevação — pior que o `pkexec` do `.deb`, que
  ao menos é um pedido só. Também combina com HKCU no autostart e na associação.
- **`/rest/system/shutdown` em vez de sinal** porque o `syncthing serve` é um monitor com a
  instância real como filha, e ela segura a trava do `--home`. No Windows um `kill` é
  `TerminateProcess`: derrubaria só o monitor e deixaria a filha travando o próximo início — o
  mesmo defeito que já custou ≈15 mil "Failed to acquire lock" no servidor. De quebra, o
  encerramento no Linux também ficou melhor (o banco fecha direito antes do SIGINT).
- **Mutex `Local\`, não `Global\`**: `FindWindowEx` só alcança a própria sessão do Windows, então
  um mutex global diria "já existe" sem haver ninguém para receber o repasse.
- **O instalador grava a resposta do autostart, mas não o autostart**, por dois motivos. Antes do
  primeiro login não há sessão: subir no logon ali não sincronizaria nada, só abriria um app vazio.
  E o app já ligava o autostart sozinho na primeira sessão (para a sincronização não parar em
  silêncio a cada reinício) — sem gravar o "não quero", a caixa desmarcada seria uma promessa
  falsa, desfeita no primeiro login. É também por isso que a caixa não aparece numa atualização:
  dali em diante quem manda é Conta → Preferências, e remarcá-la religaria o que a pessoa
  desligou lá.
- **Fechar o app é o instalador pedindo ao próprio app, não o Restart Manager** (o
  `CloseApplications` do Inno): o Restart Manager fecha mandando `WM_CLOSE`, que este app
  intercepta de propósito — com sessão ativa o X esconde a janela e a sincronização continua —, e
  depois do tempo dele mataria o processo à força, deixando o Syncthing órfão. Por isso o
  `AppMutex` serve só de rede de segurança, e quem conduz é o `[Code]`: pergunta, chama `--quit` e
  espera o mutex sumir.
- **Desinstalar não apaga a configuração por padrão**: é nela que vive a identidade de
  sincronização deste computador (as chaves do Syncthing). Apagar sem perguntar faria quem só
  queria reinstalar perder o pareamento com o servidor.

## Descartado / limites
- **MSIX** (o item que o roadmap deixou em aberto): a sandbox atrapalha justamente o que este app
  faz — subprocesso próprio, pastas arbitrárias escolhidas pelo usuário, autostart e associação de
  arquivo. O `.exe` do Inno cumpre o papel.
- **Cloud Files API** (os "arquivos sob demanda" nativos do Windows, com nome normal e download
  transparente): fica como possibilidade futura, como `docs/decisoes/arquivos-sob-demanda.md` já
  previa. Esta rodada replica o `.fbsync`, com as mesmas limitações do Linux (nome muda, sem
  miniatura, programas não abrem o marcador direto).
- **Integração com o Explorer** (pasta no painel de navegação, ícones de status sobrepostos):
  exigiria uma shell extension COM; fora desta rodada por decisão do usuário.
- **Bandeja no nosso runner** (`Shell_NotifyIcon`): era o plano B caso os *native assets* do
  `tray_manager` não compilassem com MSVC. Compilaram, então o Linux e o Windows seguem com um
  caminho de código só.
- **Job Object** para derrubar o Syncthing se o app morrer de repente (crash, "Finalizar tarefa"):
  não implementado. O que existe cobre toda saída normal — inclusive desligar o Windows. Uma morte
  violenta do app ainda pode deixar o Syncthing rodando, segurando a trava do `--home`, e o
  próximo início falha nela. **O app não derruba sobras antes de subir** (o servidor derruba, com
  o `killHome` de `syncthingmgr/proctree_unix.go`, que lê `/proc` e por isso não existe no
  Windows). Lacuna conhecida, anterior a esta decisão e não coberta por ela.
- **Assinatura de código**: não há. A primeira instalação manual mostra o aviso "O Windows
  protegeu seu PC" (editor desconhecido). A atualização automática não passa por isso, porque o
  arquivo é gravado pelo próprio app e não carrega a marca de origem da internet.
- **A sessão salva fica no Gerenciador de Credenciais** (`flutter_secure_storage_windows`, DPAPI) e
  **não** é apagada ao desinstalar, nem pela pergunta sobre a configuração: o instalador não tem
  como saber o nome exato das entradas do plugin, e errar o chute apagaria nada em silêncio. O
  token expira por conta própria; quem quiser limpar na hora usa "Sair" no app antes de
  desinstalar.
- **Duas sessões do Windows do mesmo usuário ao mesmo tempo** (RDP + console) subiriam dois apps,
  porque o mutex é por sessão. O Syncthing recusa a trava do `--home` e o app mostra erro; não foi
  tratado.
