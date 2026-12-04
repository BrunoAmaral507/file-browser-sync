# Reinstalar o app Android sem perder a pasta (2026-10-30)

## Contexto

Um usuário desinstalou o app Android e instalou de novo com a mesma conta. A pasta que
sincronizava no celular não voltou: foi parar em **Sincronização**, a aba das pastas da conta que
*não* estão neste aparelho, indistinguível de uma que só existiu no PC.

O vínculo "pasta do servidor ↔ pasta do celular" mora só em
`getApplicationSupportDirectory()/sync_state.json`, e o Android apaga esse diretório junto com o
app. A regra que divide as duas telas é `states.containsKey(folder.id)`, então sem o arquivo tudo
cai em "não neste celular".

O servidor não ajuda, e isso é de propósito: `SyncFolder` (`server/sync/models.go`) não tem campo
de dispositivo nem de caminho local, e o Android nem cria um `DeviceLink`. Não há a quem
perguntar.

Mas havia uma peça desperdiçada: o `.fbsync-sync-marker`, que o engine grava **dentro da pasta do
celular**, no armazenamento compartilhado — ele **sobrevive à desinstalação**. Era um arquivo
vazio, lido só para distinguir "pasta genuinamente vazia" de "trocaram o armazenamento". No
desktop o marcador equivalente do Syncthing (`.stfolder/syncthing-folder-<hash>.txt`) carrega
`folderID:`; é por isso que lá uma pasta se identifica sozinha pelo disco, e aqui não.

Havia também um segundo problema, invisível até alguém medir: re-vincular gravava a linha-base
**vazia**, e aí a primeira passada via todo arquivo como alterado nos dois lados. No modo
bidirecional isso faz cópia de conflito de **cada** arquivo presente nos dois lados — não só dos
divergentes — e re-envia o resto. Cada re-envio faz o servidor arquivar o substituído em
`.stversions`: uma segunda cópia inteira da pasta, contra a cota do dono.

## Decisão

**O marcador passa a identificar a pasta, e o app procura por ele.**

1. **`sync_marker.dart`** — o marcador carrega `folderID`, `server`, `markedAt` e `lastSyncAt`, em
   linhas `chave: valor` (como o do Syncthing, não JSON: é um arquivo que a pessoa pode abrir num
   gerenciador, e linha truncada ainda parseia).
2. **`marker_scan.dart`** — numa instalação nova, varre o armazenamento atrás de marcadores e a
   tela oferece "Retomar aqui" já com o caminho.
3. **`resumeBaseline`** — retomar não recomeça do zero.
4. **`allowBackup="false"`** — o estado do app deixa de ir para o Google.

### Por que a regra de retomada não é a óbvia

A primeira ideia foi "semear a linha-base onde local e remoto já concordam". **Não funciona**, e
isso é o achado que decidiu o desenho: mtime só é comparável **dentro de um lado**. Um envio é
carimbado com a hora em que o servidor gravou (`writeFile`, e nada no caminho HTTP chama
`Chtimes`); um download, com a hora em que terminou aqui (grava num `.fbsync-part` e renomeia).
Duas cópias do mesmo arquivo praticamente nunca compartilham mtime, então a regra seria segura e
**inerte**.

O que é comparável é cada lado contra o `lastSyncAt` que o marcador carrega. Um nome só entra na
linha-base quando está nos dois lados, os tamanhos batem, e **nenhum** dos lados foi tocado desde
o `lastSyncAt` (2 s de folga, para o arquivo transferido durante aquela última passada).

**A invariante inegociável:** um nome nunca entra em só um dos dois mapas, e nunca quando falta em
algum dos lados. `prevLocal != null && local == null` é exatamente o sinal "este celular apagou
isto" — semear um ausente inventaria uma exclusão e apagaria a cópia do servidor.

**Limite inerente, dito na tela e não só no código:** arquivo apagado de um dos lados com o app
desinstalado não é visto como apagado e volta. É a direção segura; a alternativa seria apagar a
partir de estado não verificável. Por isso o aviso de retomada diz "Nada foi apagado".

## O que foi descartado

- **Gravar a linha-base inteira no marcador.** Tornaria a retomada exata e honraria exclusões.
  Vira uma segunda fonte de verdade que diverge do `sync_state.json`, escreve centenas de KB na
  pasta do usuário a cada 15 min (precisando de temp+rename para sobreviver ao WorkManager), e
  expõe a lista de arquivos a qualquer app com acesso ao armazenamento. O que ela compra de único
  é propagar exclusões a partir de estado não verificável — a coisa mais perigosa de errar. É
  aditivo: dá para fazer depois, com a inferência como fallback.
- **Confiar no backup do Android.** Foi na direção oposta, desligado explicitamente. A metade útil
  não funciona (sideload nunca dispara restore), a das credenciais só atrapalha (Keystore não é
  exportado, e `login()` relança se não conseguir gravar), e restore entre aparelhos é perigoso:
  caminhos absolutos e uma linha-base velha propagam exclusões que ninguém pediu.
- **Vincular sozinho o que a varredura achar.** Faria o app voltar a sincronizar uma pasta que a
  pessoa pode não querer mais aqui. Um toque em "Retomar" não é o que estava pesando.
- **Migrar o diretório privado, como no desktop.** Impossível: trocar o `applicationId` faz do
  APK um *outro* app, e o diretório do antigo é inacessível por isolamento de UID.

## Resolvido depois

O **backup de fotos** tinha o mesmo buraco e esta correção não o alcançava: sem pasta, não havia
onde pôr marcador, e `uploadedPhotoIds` morria na desinstalação. Em 2026-10-31 o backup de fotos
foi **removido** do app — ver `remover-backup-de-fotos.md`.
