# Padronização de nomes e idioma

## Contexto
O projeto nasceu como "Levia (nome placeholder)" e foi renomeado para "File Browser Sync" em
2026-10-09 — mas só nas telas. Por baixo, "Levia" continuava em tudo: pacotes Dart
`levia_desktop`/`levia_mobile`, binário `levia_desktop`, pacote `.deb` `levia-desktop`,
`applicationId` do Android num domínio de empresa (`br.com.….levia_mobile`), mutex e `AppUserModelId` do Windows
`com.levia.levia_desktop`, canal `levia/window`, chaves do chaveiro `levia.*`, container e imagem
Docker `levia-fb`, volumes `filebrowser_levia-fb-*`, sufixo de versão do Syncthing `+leviaN`.
A decisão registrada até então era **não renomear**, por risco/benefício.

Em 2026-10-27 o projeto passou a ser preparado para um repositório público. Isso mudou as duas
pontas do cálculo: o benefício deixou de ser estético (qualquer pessoa lendo o repo veria dois
nomes para o mesmo produto) e o risco caiu a quase zero — o app não está na Play Store e as únicas
instalações existentes são de teste, então nunca vai ser mais barato do que agora.

No mesmo movimento, os comentários do código estavam divididos entre português e inglês.

## Decisão
- **Infraestrutura Docker**: projeto, container e imagem `file-browser-sync`; volumes
  `file-browser-sync_{config,database,files}`.
- **Identidade do app**: pacotes Dart `fbsync_desktop`/`fbsync_mobile`, binário `fbsync_desktop`,
  pacote `.deb` `fbsync-desktop`, canal `fbsync/window`, chaves do chaveiro `fbsync.*`, e
  `applicationId` do Android + mutex/`AppUserModelId` do Windows
  `io.github.brunoamaral507.filebrowsersync`.
- **Binário do Syncthing**: o sufixo que marca os nossos patches passou de `+leviaN` para
  `+fbsync<N>g<hash>` (`syncthing --version` → `v2.1.3+fbsync1g22decac`).
- **Um compose só**: o `compose.windows.yaml` deixou de existir. O fuso vem de `TZ` escrito
  direto no `compose.yaml` — sem `.env`, porque um arquivo inteiro para uma variável não se paga.
- **Nada em volume do Docker**: os dados do servidor são pastas comuns em `./data`
  (`config`, `database`, `files`), bind mount como `./backups` e `./dist/apps` já eram. Um
  `networks:` explícito no fim do arquivo nomeia a rede `file-browser-sync` em vez de
  `file-browser-sync_default`.
- **Comentários e mensagens de script em inglês**; **textos que o usuário lê continuam em
  português** (diálogos do instalador, `.desktop`, rótulos de estado, mensagens de tela), e a
  documentação em `docs/`, `CLAUDE.md`, `docs/PRODUCT.md`, `docs/DESIGN.md` e `docs/PADROES_DO_PROJETO.md`
  também. O `README.md`, que é a face pública, é em português desde 2026-12-04 (era em inglês).
- **Credenciais fora do repositório**: os testes de integração leem `FB_TEST_USER` e
  `FB_TEST_PASSWORD` (documentadas no README) em vez de uma senha fixa no código.
- **README nos dois idiomas**: `README.md` em português (o padrão, desde 2026-12-04) e
  `README.en.md` em inglês (antes `README.md` era o inglês e `README.pt-BR.md` o português), cada um
  com um seletor para o outro na primeira linha.
- **Imagem publicável**: `scripts/publish-image.sh` envia para o Docker Hub (ou outro registry),
  com `--multi-arch` opcional. O `Dockerfile` ganhou `ARG APP_VERSION` (a versão passa a ser
  compilada no binário, em vez de `(untracked)`) e leva as licenças do filebrowser e do Syncthing
  mais os patches em `/licenses`.

## Por quê
- **`io.github.<usuário>.<app>` em vez de um domínio próprio**: o identificador de um app deve sair
  de algo que você controla. O identificador anterior dependia de um domínio que pode mudar de mão;
  a conta do GitHub é estável e o esquema é aceito pela Play Store. Em minúsculas porque é a
  convenção de pacote Java/Android — maiúsculas geram aviso de lint.
- **`fbsync_*` e não `file_browser_sync_*`**: casa com o sufixo `+fbsyncN` do binário do Syncthing e
  não deixa um import de 30 caracteres em 43 arquivos.
- **Os marcadores antigos continuam sendo lidos** (`.levia-paired-with-server`,
  `.levia-sync-marker`): uma instalação anterior ao rename já está pareada, e no Android um
  marcador ausente é exatamente o sinal de "a pasta trocou de armazenamento" — sem essa leitura, a
  primeira passada depois de atualizar dispararia a proteção e assustaria sem motivo. Ao gravar,
  sempre o nome novo.
- **Pastas em vez de volumes do Docker**: um volume nomeado vive em
  `/var/lib/docker/volumes`, onde fazer backup, inspecionar ou mover para outro disco exige um
  container auxiliar. Como os arquivos deste produto já moram em discos externos por design, uma
  pasta é o formato natural: `cp`, `rsync` e um `ls` resolvem. O preço é a permissão — o
  entrypoint não faz `chown`, então as pastas têm de ser de UID 1000.
- **Comentários em inglês, interface em português**: o código é o que um colaborador externo lê; a
  interface é o que o usuário lê. São públicos diferentes. Traduzir um comentário que **cita** um
  rótulo da tela (`// "Administração": tudo que configura a instância`) seria pior que não
  traduzir: o comentário passaria a apontar para texto que não existe.

## Descartado / limites
- **Renomear os pacotes internos `lv_ui`/`lv_api_client`/`lv_sync_engine` e o prefixo de classe
  `Lv*`**: são 202 ocorrências invisíveis para o usuário, sem nenhum ganho — o custo é todo em
  churn de diff.
- **Renomear a keystore `levia-release.jks`**: ela é referenciada pelo `key.properties` local (fora
  do repositório). Renomear exigiria editar um arquivo que não é versionado, com risco de perder o
  acesso à chave de release por um erro de digitação.
- **Renomear o AVD local `levia_test`**: vive fora do repositório, na máquina de quem testa.
- **Migrar as chaves do chaveiro**: `levia.token` e companhia viraram `fbsync.*` sem migração, então
  a sessão salva é perdida uma vez e é preciso logar de novo. Migrar exigiria ler as duas chaves em
  todo acesso para sempre, por um login a menos.
- **Traduzir os ~2.900 linhas de documentação para inglês**: avaliado e descartado. São documentos
  de trabalho mantidos por quem escreve em português; o README avisa em que idioma estão.
- **Autocorreção do autostart no Windows**: o valor `FileBrowserSync` em
  `HKCU\...\Run` guarda o caminho do executável, que mudou de nome. Numa
  **atualização** por cima de uma instalação anterior ao rename, esse valor passa a
  apontar para um `levia_desktop.exe` que o `[InstallDelete]` acabou de remover, e o
  app não o reescreve (a escolha já está marcada como decidida em
  `autostartDecided`). Por isso: **desinstalar a versão anterior antes de instalar a
  renomeada**. Uma autocorreção (comparar o comando gravado com
  `commandFor(Platform.resolvedExecutable)` e reescrever quando divergir) resolveria
  isso e também o caso de mover a pasta de instalação — não implementada ainda.
- **Renomear os 25 nomes de teste em português** (`test('pasta que parece vazia…')`): aparecem na
  saída do `flutter test`, não no produto. Pendente, de baixa prioridade.
