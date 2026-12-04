# Pastas deste aparelho × pastas da conta (2026-10-30)

## Contexto

`GET /api/sync/folders` devolve **todas as pastas da conta**, e até aqui os dois apps desenhavam
um cartão igual para cada uma — a que roda neste aparelho e a que foi sincronizada no PC Linux.
Ver as pastas dos outros aparelhos é um acerto (quase nenhum concorrente mostra), mas misturá-las
não:

- No Android a pasta de outro aparelho aparecia como *"abc · Não sincroniza neste celular ·
  Enviar e receber"*, e o menu dela oferecia **Pausar** e **Parar de sincronizar** — esta última
  apagando a pasta **do servidor**. Não havia nenhuma forma de trazê-la para o celular.
- Com várias pastas em vários aparelhos, as duas naturezas se confundem numa lista só.
- E o Android abria em **Arquivos listando o servidor inteiro**, como a web, enquanto o que ele
  de fato tinha no telefone ficava escondido em Sincronização.

## Decisão

**Separar por tela, não por rótulo.** Cada tela responde a uma pergunta só:

| | Android | Desktop (Linux/Windows) |
|---|---|---|
| O que está **neste aparelho** | **Arquivos** (1º da gaveta): as pastas sincronizadas aqui, navegáveis, com pausar / parar / sincronizar agora | **Sincronização** (1ª aba, como sempre) |
| O que está **na conta, não aqui** | **Outros aparelhos** (4º da gaveta): só isso, cada uma com "Sincronizar neste celular" | **seção no fim de Sincronização**, visível só quando há o que mostrar |
| O **servidor inteiro** | **Arquivos do servidor** (2º da gaveta): o navegador de antes | não tem — é o gerenciador de arquivos do sistema |

No desktop não existe aba "Arquivos" porque ele sincroniza para o sistema de arquivos de verdade;
a aba Sincronização já é "o que está neste computador".

A regra que divide as duas listas é **uma linha**, e é local:

- Android: `states.containsKey(folder.id)` — o `sync_state.json`
  (`lib/src/sync/sync_state_store.dart`).
- Desktop: `folderIsHere` (`lib/src/sync/folders_here.dart`), sobre
  `SyncthingLocalEngine.folderPaths()` = `GET /rest/config/folders` do Syncthing local.

**"Sincronizar neste aparelho"** escolhe a pasta local e registra só a metade de cá:
`SyncCoordinator.linkLocalFolder` no Android, `SyncCoordinator.adoptFolder` no desktop. **Nenhuma
chamada cria nada no servidor** — a pasta já é oferecida a todos os aparelhos do dono desde o
pareamento (`sync.Service.PairDevice`/`CreateFolder`) e aos convidados por
`sharing.Manager.Reconcile`. No desktop, `engine.addFolder` é idempotente por `stFolderId`.

**Parar de sincronizar passou a ter duas palavras diferentes**, porque sempre foram duas coisas:
"Parar de sincronizar neste aparelho" (só esquece o vínculo local; a pasta volta para Outros
aparelhos) e "Remover a pasta da sincronização" (o `DELETE` de antes).

## Por quê

- **O servidor não sabe qual aparelho sincroniza qual pasta, e não dá para fingir que sabe.**
  `SyncFolder` (`server/sync/models.go`) não tem campo de dispositivo; `DeviceLink` e `SyncFolder`
  são listas irmãs, nunca cruzadas. A config do Syncthing do servidor tem um `devices[]` por
  pasta, mas ele é derivado por regra — *todos* os aparelhos do dono + os dos convidados — então
  diz "quem **pode**", não "quem **registrou**". Por isso os textos dizem
  **"Na sua conta, não neste celular"** e nunca "no seu PC Linux": é o máximo que é verdade.
- **Pasta compartilhada sem cópia local deixa de ser invisível.** Os dois apps escondiam esse
  caso, justamente porque não havia como adotá-la; no Android isso significava que uma pasta
  compartilhada nunca poderia ser sincronizada. Agora ela aparece em Sincronização / Outros
  aparelhos, com o botão.
- **Arquivos passa a ser o que o app tem a mais que a web.** Abrir um arquivo lá não baixa nada e
  funciona sem internet. O navegador do servidor continua existindo, a um toque de distância —
  tirá-lo deixaria o celular sem como ver o que não está sincronizado, e o armazenamento de um
  telefone não comporta sincronizar tudo.

## O que foi descartado

- **Duas seções na mesma tela** (cabeçalhos "Neste computador" / "Em outros aparelhos") em vez de
  telas separadas: continua sendo uma lista só, que é o que confunde quando há muitas pastas.
- **Mostrar as de outros aparelhos só dentro de "Sincronizar pasta"**: some da vista, e o pedido
  era justamente poder ver o que a conta tem em outro lugar.
- **Tirar o navegador do servidor do Android**: perde-se abrir qualquer arquivo que não esteja
  sincronizado, sem ganho nenhum — ele não atrapalha como item próprio da gaveta.
- **Nomear o aparelho** ("sincronizada no seu PC Linux"): exigiria trabalho novo no servidor em
  cima de um sinal ruim (`/rest/db/completion` por dispositivo × pasta, que o `stclient.go` do
  servidor nem expõe). Fica para um plano próprio, se virar prioridade.
- **Subpastas navegáveis em Arquivos**: o `PollingSyncEngine` do Android é plano de propósito
  (ver o doc dele). Elas aparecem na lista, apagadas, dizendo que não sincronizam — esconder
  faria o usuário achar que perdeu arquivos.

## Atualizado em 2026-11-09

Três coisas mudaram depois de um teste real do usuário, nos dois apps.

- **No desktop, "Outros aparelhos" deixou de ser aba e virou seção no fim de Sincronização.**
  Como aba ela ficava permanentemente vazia para quem tem um computador só, e na instalação nova
  — quando ela é *tudo* o que existe — escondia todas as pastas atrás de uma aba que ninguém tinha
  motivo para clicar, com Sincronização vazia na frente. A tela já calculava as duas metades
  (`folderIsHere`/`foldersElsewhere`) e jogava a segunda fora. `Ctrl+2` passou a ser Atividade.
- **A distinção das duas ações chegou ao desktop, que não a tinha.** `deleteFolder` sempre
  chamava `syncApi.deleteFolder` na pasta do próprio dono, então quem só queria este computador
  fora perdia a pasta no celular também — sem nada dizer isso. Agora há
  `SyncCoordinator.stopSyncingHere` (só a metade local, nenhuma chamada ao servidor), o menu tem
  os dois itens e "Remover a pasta da sincronização" não aparece em pasta de terceiro. Guarda:
  `sync_coordinator_test.dart`, contra servidor e Syncthing reais.
- **Adotar uma pasta passou a ter diálogo** (`adopt_folder_dialog.dart`). Antes ia direto para o
  seletor nativo e, quando ele voltava vazio, a função retornava calada — no Linux do usuário o
  seletor nem abriu (o `file_picker` precisa de `zenity`/`kdialog` e não avisa quando faltam).
  O caminho agora mora num campo do diálogo: o seletor preenche, digitar também vale, e confirmar
  só liga quando o caminho aponta uma pasta que existe. De quebra, a escolha entre arquivos locais
  e virtuais, que o `adoptFolder` aceitava desde sempre e ninguém passava.

No Android, a tela equivalente passou a se chamar **Outros aparelhos** (era "Sincronização", nome
de tudo e não daquela lista) e o botão saiu do `trailing` do `ListTile`, que o espremia a uma
palavra por linha.
