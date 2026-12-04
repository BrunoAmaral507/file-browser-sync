# Motor de sincronização do Android: fica o `PollingSyncEngine`, não o Syncthing

**Contexto**: o app desktop roda um Syncthing local de verdade
(`lv_sync_engine/SyncthingLocalEngine`) e o app Android não — ele tem o próprio
`PollingSyncEngine` (`apps/apps/mobile/lib/src/sync/polling_sync_engine.dart`, 515 linhas), que
envia e baixa pela API HTTP (`/api/resources`) comparando instantâneos a cada passada. São dois
motores para o mesmo domínio (`SyncFolder`, os mesmos modos, a mesma cota, a mesma Lixeira), e
ficou a pergunta de unificar — o motor, ou ao menos a interface entre os dois apps.

A pergunta é legítima e o desconforto é real: o Android é pior que o desktop em quatro pontos
concretos. Latência (passada periódica de 15 min pelo WorkManager contra ~3 s do observador do
desktop), transferência de arquivo inteiro em vez de delta, detecção de conflito própria em vez
da do Syncthing, e nada de `.stversions` do lado do aparelho.

**Decisão**: o `PollingSyncEngine` fica, e **nenhuma das duas unificações se paga**. Não é
preferência: são três limites do Android, nesta ordem de gravidade.

## 1. O Android 15 não deixa mais um Syncthing rodar em segundo plano

Um Syncthing no aparelho é um processo que precisa estar de pé para sincronizar, e a única forma
de manter isso é um *foreground service* do tipo `dataSync`. Desde o Android 15 (API 35) esse
tipo tem **orçamento de 6 horas por 24**; esgotado, o sistema chama `Service.onTimeout()`, o
serviço tem poucos segundos para parar — se não parar, `RemoteServiceException` ("A foreground
service of type dataSync did not stop within its timeout") — e, o que decide a questão,
**não é possível iniciar outro `dataSync` até a pessoa trazer o app para o primeiro plano**
(`ForegroundServiceStartNotAllowedException`). A própria documentação do Android recomenda usar
outra API em vez de `dataSync`.

Isso valeria para nós hoje: o APK publicado tem `targetSdk = 36` (conferido com
`aapt2 dump badging` na 0.3.10), e a regra se aplica a quem tem como alvo a API 35 ou mais.

A consequência é que trocar de motor **pioraria** a garantia que o app dá: depois de 6 horas
acumuladas o aparelho pararia de sincronizar até alguém abrir o app. O `PeriodicWorkRequest` de
15 min que usamos hoje não cai nessa regra, porque é uma rajada curta e não um serviço em
primeiro plano — ou seja, a arquitetura atual está mais alinhada ao Android moderno que a do
Syncthing, não menos.

## 2. O app oficial do Syncthing para Android foi arquivado

O repositório `syncthing/syncthing-android` foi arquivado em 3 de dezembro de 2024 e é somente
leitura; a última versão saiu com o Syncthing de dezembro de 2024. Os motivos declarados pelo
mantenedor foram falta de contribuições e **as políticas de publicação do Google**, que tornaram
muito difícil manter o app na Play Store. Existe um fork mantido (Syncthing-Fork, do Catfriend1),
mas é um app inteiro de terceiro, não uma biblioteca que se embute.

Isso importa duas vezes. Primeiro porque significa escrever nós mesmos o invólucro Android do
binário, sem upstream para acompanhar. Segundo porque a Fase 6 do `docs/roadmap.md` prevê
publicar na Play Store (a keystore de release existe exatamente para isso) — e a política que
ajudou a matar o app oficial é a mesma que encontraríamos.

## 3. Executar o binário exige um truque, e ele muda a cada versão do Android

Desde o Android 10, nada no diretório de dados do app pode ser executado: os arquivos lá recebem
o rótulo SELinux `app_data_file`, que não permite `execve()`. O caminho que funciona é empacotar
o binário como `lib*.so` em `jniLibs/<abi>/`, para ele ser extraído em `nativeLibraryDir`, que
tem rótulo executável — o nome tem que terminar em `.so`, mas não precisa ser biblioteca de
verdade. Relatos no Android 16 acrescentam que um binário com link estático pode morrer com
`Bad system call`, precisando ser compilado para Bionic em vez de glibc.

Nada disso é impossível, e é literalmente o que o syncthing-android fazia. É sustentação: um
truque dependente de rótulo SELinux, compilação por ABI (uns 20 MB por arquitetura no APK) e
risco de quebrar em toda versão nova do Android — para um módulo que, pelo item 1, não poderia
nem ficar de pé.

## E a "unificar a interface"?

Também não se paga, e isso é mensurável: os dois `SyncCoordinator` já conversam com o servidor
pelo **mesmo** `lv_api_client`, e a sobreposição pública entre eles é de três métodos que são
delegações de uma linha (`createFolder`, `setFolderPaused`, `deleteFolder` — e mesmo nestes a
*metade local* é diferente por natureza: um registra pasta no Syncthing, o outro grava um vínculo
no `sync_state.json`). O resto não tem contraparte: `ensureReady`/`watchLocalEvents`/`dispose` só
existem porque há um processo para subir e derrubar; `linkLocalFolder`/`resumeLocalFolder`/
`inspectLocalFolder`/`syncFolder`/`syncAll` só existem porque não há.

Extrair uma interface comum sobre isso acrescentaria uma camada sem remover código, e forçaria as
duas metades locais — que fazem coisas genuinamente diferentes — a caber numa assinatura só. O que
de fato valia compartilhar já está compartilhado: o cliente da API, os modelos de domínio, os
textos (`sync_copy.dart`, `friendly_error.dart` em `lv_api_client`) e o tema (`lv_ui`). A
*interface de usuário* é diferente de propósito, não por falta de unificação — gaveta no Android,
abas no desktop (ver `docs/decisoes/pastas-por-aparelho.md`).

## O que fazer com a lacuna real, então

Dos quatro pontos em que o Android é pior, o que a pessoa sente é a **latência**: um arquivo
mudado no servidor aparece no celular na próxima passada, não em segundos. E esse se resolve sem
Syncthing nenhum, com o que já existe: o servidor já publica um WebSocket de eventos
(`GET /api/sync/events`, `syncEventsHandler`, filtrado pelas pastas do usuário autenticado) que o
desktop consome e o Android **não** — nenhuma referência a ele em `apps/apps/mobile/`. Com o app
aberto, assinar esse fluxo e disparar uma passada ao primeiro evento da pasta troca "até 15 min"
por "poucos segundos" no caso que a pessoa está olhando, reusando infraestrutura pronta e sem
tocar em segundo plano, bateria ou permissão.

**Feito em 2026-11-08** (`SyncCoordinator.startLiveSync`, ligado pela sessão em
`session_provider.dart`): o app assina `watchEvents()` ao entrar e, a cada `LocalIndexUpdated`
de uma pasta vinculada aqui, roda uma passada depois de 3 s de espera para juntar a rajada.
Medido no emulador contra o servidor real: arquivo gravado pela web aparece no celular em
**3–5 s** (eram até 15 min), com as duas pontas idênticas e sem cópia de conflito. A passada da
própria subida faz o servidor varrer e devolver mais eventos — por isso há guarda de passada em
curso, e a conta fecha numa passada extra que não acha nada.

Os outros três (delta, conflito, versões no aparelho) ficam como são: exigem o protocolo do
Syncthing e caem no item 1.

**O que foi descartado**:

- **Embutir o Syncthing no app Android** — os três itens acima.
- **Uma interface `SyncEngine` comum aos dois apps** — três delegações de uma linha de
  sobreposição real; seria camada sem subtração.
- **Unificar os dois `SyncCoordinator` num pacote compartilhado** — pela mesma medição; o que era
  comum já saiu para `lv_api_client` quando foi criado.
- **Trocar o `PeriodicWorkRequest` por um serviço em primeiro plano** para encurtar a latência de
  segundo plano: é exatamente o que o item 1 limita a 6 h por 24, com proibição de reinício
  depois. A latência de segundo plano continua sendo os 15 min do WorkManager, que é o mínimo que
  o Android concede a trabalho periódico.

**Os 15 min foram medidos em 2026-11-11**, pela primeira vez (até então o disparo periódico
nunca tinha sido observado — `cmd jobscheduler run -f` não o força). No emulador, com uma pasta
vinculada e o processo do app **morto** (`am kill`, que não marca force-stop e por isso não
cancela o agendamento): `dumpsys jobscheduler` mostrou o trabalho com `Minimum latency:
+14m59s896ms`, e no vencimento o próprio sistema subiu o processo — `Start proc 4135:… for
service {…androidx.work.impl.background.systemjob.SystemJobService}` — e o arquivo que esperava
no servidor apareceu na pasta do celular. O caminho inteiro funciona: isolate do WorkManager,
credenciais lidas do armazenamento seguro, idioma aplicado, passada executada.

**Fontes** (consultadas em 2026-11-08):
<https://developer.android.com/develop/background-work/services/fgs/timeout>,
<https://developer.android.com/about/versions/15/behavior-changes-15>,
<https://forum.syncthing.net/t/syncthing-android-public-archived/23360>,
<https://github.com/syncthing/syncthing-android>.

## Arquivos grandes (2026-12-01, APK 0.3.27)

**Contexto**: um arquivo de 1,36 GB num celular real parou três vezes, recomeçou do zero e foi enviado
por dois caminhos ao mesmo tempo (app aberto + WorkManager); todas as pastas apareceram com erro.

**Decisão**
- **Retomar**: `FilesApi.uploadFile` dá a cada envio uma chave (instalação + tamanho + mtime); o
  servidor a guarda 24 h (15 min para a web) e o `HEAD` diz de onde continuar. Antes do último pedaço
  o arquivo é conferido de novo: versões diferentes nunca se juntam.
- **Um por vez**: `PassLock` (porta nomeada do `IsolateNameServer`; trava de arquivo não serve, os dois
  isolates são o mesmo processo). No servidor, `tusLocks` serializa os pedidos do mesmo temporário e
  um envio substituído recebe 423.
- **Sem conexão não é erro** (`isConnectionError`): a linha-base fica como estava, "Aguardando
  conexão", e as pastas seguintes não são tentadas.
- **Progresso** (`SyncActivity`), inclusive o do segundo plano.
- **Tela apagada**: `TransferService` (foreground service `dataSync` + wake lock), só para passadas do
  app aberto; em segundo plano o Android não deixa iniciar um, e o envio é retomado.

**Medido no emulador** (API 36): 1 GB com tela apagada e Doze forçado não parou; rede cortada 25 s e
processo morto retomaram, SHA-256 idêntico; passada real do WorkManager no meio não tocou no envio.

**Limites**: o que chega do servidor (download) ainda recomeça; reiniciar o servidor perde as
retomadas; fechar o app pelos recentes para a transferência (a próxima continua); `dataSync` tem 6 h
por dia e exige declaração na Play Store.

## O app na frente toma a vez do segundo plano (2026-12-01, APK 0.3.28)

**Contexto**: no celular real, um arquivo de 700 MB copiado para a pasta por outro app foi enviado só
pelo WorkManager: ~10 min por vez, sem notificação, e parado 4 min entre uma rodada e outra — mesmo
com o app aberto. Dentro da pasta não aparecia progresso nenhum.

**Decisão**
- Com o app em primeiro plano e o segundo plano relatando atividade, `takeOverFromBackground` manda
  `PassLock.askToYield()`. O segundo plano (`shouldYield`) para entre arquivos ou entre pedaços de um
  envio (`PassYielded`, contabilizado como uma queda de conexão: a linha-base do que já foi feito fica
  gravada, sem "Aguardando conexão" e sem aviso de falha), solta a trava, e o app roda a passada com o
  `TransferService`. A chave do envio depende só do arquivo, então é o **mesmo** envio que continua.
- Só em primeiro plano (`AppLifecycleListener` + `lifecycleState == resumed`): por trás, o Android
  recusa o foreground service e o app não ganharia nada.
- Download em andamento no segundo plano não é interrompido no meio (recomeçaria do zero): para no
  arquivo seguinte.
- A tela da pasta mostra a mesma linha e barra da lista (`FolderActivityBar`) e relê a lista ao fim.

**Testado**: `sync_big_files_test.dart` (tomada de vez com POST único, pedido atravessando isolates, a
barra dentro da pasta). Não testado no emulador nem no celular.

## Pedaço travado: corta em 60 s (2026-12-01, APK 0.3.29)

**Contexto**: no celular real, um envio parou em 290 MB e ficou 36 min parado. Cada pedaço esperava
até 5 min pela resposta (`.timeout`), e o `.timeout` não cancela o pedido: a conexão muda seguia
aberta. As 5 novas tentativas travaram do mesmo jeito. Só a rodada seguinte do segundo plano, com um
cliente novo, andou.

**Decisão**: `LvApiClient.tus` usa `AbortableStreamedRequest` e um vigia (`tusStall`, 60 s) que
reinicia a cada pedaço de 256 KB aceito pela conexão e continua contando à espera da resposta. Sem
nada andar, o pedido é **abortado**, o que fecha a conexão, e a tentativa seguinte abre outra. Vira
`TimeoutException`, que é queda de conexão: retoma de onde o servidor diz.

**Testado**: `upload_stall_test.dart` (servidor que lê o pedaço e não responde; exige a conexão
fechada, e falha numa versão que só desiste sem abortar); no emulador, um pedaço travado de propósito
foi retomado em 59 s, e o arquivo de 700 MB chegou com o SHA-256 idêntico.

Da mesma leva: "Copiando para a pasta…" assim que o arquivo é escolhido (o Android copia antes de
entregar, ~5 s em 700 MB, antes sem nada na tela); a cópia temporária do seletor é apagada também
quando a cópia falha; pasta "Na fila" mostra um relógio, não a roda de quem está sincronizando.

**0.3.30**: o "Copiando…" e o pedido de passada ficavam presos à tela da pasta. Voltar no meio da
cópia fechava a tela, e o `ref` depois disso lança: a cópia era abandonada e nada sincronizava até
outra passada. Agora "copiando" é um estado de `FolderActivity` (aparece na lista e dentro da pasta)
e a tela guarda o coordenador ao abrir. Conferido no emulador voltando 1 s depois de escolher o
arquivo: a lista mostrou "Copiando…" e em seguida o envio.

**0.3.31**: a faixa de versão nova mostra "Baixando a versão X… N%" com barra (antes, só uma roda),
e o fim de um envio/recebimento que mostrou a notificação de progresso troca-a por "Sincronização
concluída" (`TransferService.done`, id próprio, some ao tocar ou com a próxima transferência). Só
arquivo que terminou de verdade entra nela (`onFileDone` do motor); passada cortada, cedida ao app
ou sem rede só tira a de progresso, sem aviso.

**0.3.32**: abrir o app (ou voltar a ele depois de 5 min) roda uma passada de todas as pastas — um
envio parado por fechar o app pelos recentes esperava até 15 min. E um arquivo apagado ou mudado no
meio do envio para em ~1 s (`FileChangedMidway`, olhado a cada segundo de leitura): antes o envio ia
até o fim (o arquivo aberto continua legível) e a pasta acusava erro. A linha-base fica como estava,
e a passada seguinte vê o que aconteceu com ele.
