# Remover o backup de fotos do Android (2026-10-31)

## Contexto

O app Android tinha dois motores de sincronização: o `PollingSyncEngine`, que sincroniza uma
pasta comum do celular pela API do produto, e o `PhotoSyncEngine`, que enviava a galeria pelo
MediaStore (`photo_manager`).

O que puxou o assunto foi um defeito do segundo. A lista de "o que já subiu"
(`uploadedPhotoIds`) morava no `sync_state.json`, diretório privado que o Android apaga junto com
o app. Depois de uma reinstalação a próxima passada reenviava a galeria inteira para os mesmos
nomes (`<assetId>_<título>`), e o servidor, ao sobrescrever, arquivava cada original em
`.stversions` — uma cópia completa da galeria como versões, contra a cota.

## Decisão

**Remover o backup de fotos.** O app trabalha só com arquivos.

Saíram ~250 linhas e uma dependência: o motor (119 linhas), o ramo do sentinela no
`SyncCoordinator`, a interface em Arquivos (o atalho, o ícone da barra, o botão do estado vazio,
o caso especial da linha e do diálogo), o campo `uploadedPhotoIds`, 10 textos nos dois idiomas, o
`photo_manager` e as permissões `READ_MEDIA_IMAGES`/`READ_MEDIA_VIDEO` do nosso manifest.

De brinde, `SyncCoordinator.isBackground` virou código morto e saiu junto: ele existia só para
contornar o `photo_manager` quebrar no isolate headless do WorkManager (os métodos de permissão
dele dependem de uma `Activity`). Com o motor fora, a armadilha some do projeto.

### A conta, com os contras na mesa

A recomendação de quem analisou era **manter e corrigir** — o conserto era listar a pasta do
servidor antes de enviar e pular o que já estava lá, ~40 linhas. A decisão foi pela remoção, e
estes são os argumentos que ela venceu, registrados porque passam a ser propriedade do produto:

1. **Nada mais é "só enviar, nunca apagar".** Era o que o `PhotoSyncEngine` fazia de propósito
   (*"something the user recorded is never something a sync pass should delete based on what the
   server has"*). O `PollingSyncEngine` não tem esse modo: em `receiveOnly` (o celular envia),
   apagar uma foto do celular para liberar espaço **apaga a cópia do servidor**.
2. **Fotos passam a exigir "Acesso a todos os arquivos".** Pasta de mídia não abre com a
   permissão do seletor — o comentário do motor dizia "confirmed on-device". Quem só queria
   backup de fotos se resolvia com a permissão de galeria, bem mais fácil de pedir e de declarar
   na Play Store.
3. **Cobertura menor.** O MediaStore pegava o álbum "All": câmera, capturas de tela, WhatsApp,
   downloads. Sincronizar `DCIM/Camera` pega só a câmera.

A favor da remoção pesaram: menos código e uma dependência a menos, um segundo conjunto de
semânticas a manter, e a armadilha do isolate. **Não havia dado real em jogo** — tudo no servidor
era teste.

Evidência de que as duas coisas tinham mesmo trabalhos diferentes, colhida no servidor de teste:
a pasta `camera-teste` (sync de pasta sobre fotos) tinha 4 fotos, **8 cópias de conflito** de dois
dias e 24 arquivos em `.stversions`; a `fotos-aparelho` (backup) tinha 14 arquivos e nenhuma
versão.

## O que foi preciso cuidar

Uma entrada antiga no `sync_state.json` cujo `localPath` é o sentinela `__media_store_photos__`.
Sem o ramo que a entendia, o motor de pastas trataria isso como caminho, procuraria um diretório
com esse nome e devolveria "pasta local não encontrada" para sempre — uma pasta quebrada em
Arquivos, sem jeito de remover.

`SyncStateStore.load` **descarta** essas entradas, e a constante ficou com o nome do que ela é
agora: `legacyPhotoBackupLocalPath`. Mesmo espírito com que o projeto ainda lê
`.levia-sync-marker`.

A pasta "Fotos do aparelho" no servidor não é tocada: vira uma pasta comum da conta, some de
Arquivos e aparece em Sincronização.

## O que não saiu, ao contrário do esperado

As permissões `READ_MEDIA_IMAGES`/`READ_MEDIA_VIDEO`/`READ_MEDIA_AUDIO` **continuam no manifest
mesclado**. Não são mais nossas: vêm do `open_filex`, que abre um arquivo baixado no app do
celular. Tirá-las exigiria um `tools:node="remove"` sobre o manifest de um terceiro, o que pode
quebrar justamente "tocar no arquivo para abrir" — e não dá para verificar sem aparelho. Ficou
como está, declarado aqui para ninguém procurar o motivo depois.

## Fica em aberto

Se a semântica de backup fizer falta na prática, o conserto natural é um quarto modo no
`PollingSyncEngine`, "só enviar, nunca apagar": o ramo de exclusão já está isolado e seria um
`if` a mais, não um motor novo.
