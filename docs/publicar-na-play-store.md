# Publicar o app Android na Play Store

Escrito em 2026-11-11, antes de existir conta de desenvolvedor. Nada aqui foi
submetido ao Google: é o levantamento do que a loja exige, o que o nosso app
hoje contraria e as respostas prontas para os formulários. Quem for publicar
**confere cada regra na página viva** (elas mudam) — as citadas estão linkadas
no fim.

## 1. O que impede hoje: o app se atualiza sozinho

`lib/src/widgets/update_banner.dart` baixa o APK de `/api/apps/` e o entrega ao
instalador do Android (`REQUEST_INSTALL_PACKAGES`). É exatamente o que a
política do Play proíbe: **um app distribuído pelo Play não pode se modificar,
substituir ou atualizar por nenhum meio que não seja o mecanismo de atualização
do próprio Play**. A regra é antiga (foi escrita por causa do Facebook) e vale
para o binário do próprio app.

Consequência prática: **ou a loja, ou o atualizador embutido — não os dois.**
Caminhos possíveis, em ordem de custo:

1. **Desligar o atualizador na build da loja.** O servidor continua servindo o
   APK para quem instala fora do Play; a build publicada não oferece
   atualização, porque quem atualiza é a loja. Custa um `--dart-define` lido em
   `UpdateBanner` (e o `REQUEST_INSTALL_PACKAGES` fora do manifest dessa build,
   senão a revisão pergunta para que serve).
2. **Não publicar na loja.** O APK pelo próprio servidor já funciona, é como o
   app é instalado hoje, e não há nenhuma regra do Google a cumprir. É a opção
   honesta para um produto auto-hospedado de uso próprio.

Nada disso foi feito: é decisão de quem publica, e sem conta não há o que
testar.

## 2. A declaração do "Acesso a todos os arquivos"

`MANAGE_EXTERNAL_STORAGE` exige o **Permissions Declaration Form** no Play
Console. A política lista como usos permitidos gerenciadores de arquivos, **apps
de backup e restauração**, antivírus e gerenciadores de documentos — e diz que a
lista não é exaustiva. Lista também o que **não** é aceito, e é aí que mora o
risco: "acesso a arquivos de mídia" e "qualquer atividade de seleção de arquivo
em que a pessoa escolhe arquivos individualmente".

Nosso enquadramento é o de **backup/sincronização de pasta**, não o de seleção
de arquivo, e a justificativa é esta (pode ir no formulário como está):

> O app sincroniza continuamente uma pasta escolhida pela pessoa entre o celular
> e um servidor que ela mesma hospeda. Para isso precisa ler e escrever todos os
> arquivos daquela pasta — inclusive os que outros apps criam e alteram depois, e
> inclusive apagamentos — sem intervenção a cada passada, e também em segundo
> plano. Não há seleção de arquivos: a pessoa escolhe a pasta uma vez e a
> sincronização é da pasta inteira, para sempre.

**A pergunta que o Google faz em seguida é "por que não o Storage Access
Framework?", e a resposta honesta é incômoda**: o SAF resolveria a escolha da
pasta (`ACTION_OPEN_DOCUMENT_TREE` dá permissão persistente a uma árvore
inteira, que é o que precisamos). O que o SAF custa é desempenho e reescrita:
todo acesso passaria a ser `DocumentFile`/`ContentResolver` em vez de `dart:io`,
o que no `PollingSyncEngine` significa trocar a varredura de diretório, o
`File.openRead`/`openWrite` e o `stat` de cada passada — e o marcador
`.fbsync-sync-marker`, que é o que faz a pasta ser reconhecida depois de
reinstalar o app. Varredura de milhares de arquivos por SAF é notoriamente mais
lenta que por caminho direto.

Ou seja: **se a declaração for recusada, o plano B não é um ajuste, é reescrever
o acesso a disco do motor.** Quem publicar deve saber disso antes de prometer
prazo.

Fato que ajuda o pedido: sem essa permissão a sincronização **apagava arquivos
no servidor** — o armazenamento restrito do Android 11+ não dá erro, só esconde
os arquivos de outros apps, e a passada seguinte lia aquilo como exclusão. Está
reproduzido e registrado (as fotos da câmera foram para a Lixeira). Não é
conveniência; sem a permissão o produto faz a coisa errada, e é por isso que o
motor confere a permissão **antes de toda passada** e para sem tocar em nada
(`StorageAccessDenied`).

## 3. A chave de assinatura

A keystore (`apps/apps/mobile/android/levia-release.jks` + `key.properties`)
existe **só nesta máquina**, fora do git. Fatos que valem antes de publicar:

- **Perder a chave depois de publicar impede atualizar o app com a mesma
  identidade.** Backup fora do checkout é responsabilidade de quem publica —
  continua não feito. O Play App Signing do Google mitiga isso: ele guarda a
  chave de assinatura final e a nossa vira só a chave de upload, que pode ser
  trocada com um pedido ao suporte. Se for publicar, **aceite o Play App
  Signing**; é a diferença entre um pen drive perdido e um pedido de suporte.
- **O certificado ainda se chama Levia**: `CN=Levia, OU=Levia, O=Levia,
  L=Desconhecido, ST=Desconhecido, C=BR`, de antes do rename de 2026-10-27. Não
  aparece para o usuário (a loja mostra o nome da conta de desenvolvedor), mas é
  imutável depois de publicado. Se isso incomoda, gerar uma chave nova é agora
  ou nunca.
- **A impressão digital publicada é**
  `a751bfdb2dca1410c5bb98ecda1dd256b7e2461c6d13d17da08fbc54b278fb42` (SHA-256).
  Um APK assinado com outra chave — em particular a de **debug**, que o `flutter
  build apk --release` usa **sem falhar** quando o `key.properties` não está lá
  — é recusado pelo Android por cima do instalado. Desde 2026-11-11
  `scripts/publish-apps.sh` confere isso e **recusa publicar** um APK que não
  seja esse, em vez de deixar o teste para a memória de quem roda.
- O Play aceita **AAB** para app novo, não APK. `flutter build appbundle
  --release` já funciona e já foi verificado uma vez (Fase 6 do roadmap).
- `applicationId` = `io.github.brunoamaral507.filebrowsersync`. Imutável depois
  de publicado.

## 4. Formulário de segurança de dados

O app não coleta nada para nós: não há servidor nosso, não há analytics, não há
relatório de falha (o do Syncthing também está desligado por decisão —
`docs/decisoes/fork-e-sync.md`). Os arquivos e as credenciais vão só para o
servidor que a própria pessoa informa no login. Responder: dados coletados =
nenhum; dados compartilhados = nenhum; o endereço do servidor e a senha ficam no
aparelho (`flutter_secure_storage`), e o backup do Android está desligado de
propósito (`allowBackup="false"`).

Vale declarar também as permissões herdadas: `READ_MEDIA_*` vêm do `open_filex`,
não são nossas (manifest mesclado), e `REQUEST_INSTALL_PACKAGES` é o item 1
deste documento.

## Fontes (consultadas em 2026-11-11)

- <https://support.google.com/googleplay/android-developer/answer/16559646> —
  atualização do próprio app fora do Play.
- <https://support.google.com/googleplay/android-developer/answer/9888379> —
  Device and Network Abuse (código executável de fora do Play).
- <https://support.google.com/googleplay/android-developer/answer/9956427> —
  usos permitidos de `MANAGE_EXTERNAL_STORAGE` e o formulário de declaração.
- <https://developer.android.com/training/data-storage/manage-all-files> — a
  permissão e as alternativas (SAF, MediaStore).
