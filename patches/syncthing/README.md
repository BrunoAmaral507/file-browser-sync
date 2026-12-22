# Patches no Syncthing

`third_party/syncthing/` é a tag oficial (`BASE_VERSION`) e **nunca é modificada**. Toda correção
nossa vive aqui, como um `.patch` numerado, aplicado numa cópia temporária na hora de compilar —
por `scripts/build-syncthing.sh`, que é o único lugar que sabe fazer isso (o `Dockerfile` da raiz
chama o mesmo script).

O binário se identifica como `<BASE_VERSION>+fbsync<N>g<hash>`: N patches, e qual conjunto — o
hash cobre o **conteúdo** dos patches, então editar um muda a versão mesmo sem mudar a contagem.

```bash
scripts/build-syncthing.sh --check     # aplicam? e os testes deles passam?
scripts/build-syncthing.sh --version   # a versão que os patches de hoje produzem
scripts/build-syncthing.sh             # compila para dist/syncthing/<os>-<arch>/
```

## Quando mexer no Syncthing

Mudar o Syncthing é permitido sempre que fizer o projeto evoluir (decisão de 2026-12-02; antes a
regra era só "quando não desse para fazer de fora"). A forma continua sendo um patch aqui, porque
é ela que dá ao binário uma versão que diz o que foi mudado e que sobrevive à troca de tag.

Para cada patch:

1. **Vale olhar primeiro se dá para fazer de fora** — configuração, REST API ou o nosso código
   costumam ser mais baratos de manter: o problema de "o Syncthing roda como dois processos"
   parecia exigir patch e era a variável de ambiente `STMONITORED`.
2. **O binário sem a nossa configuração se comporta como o original** — o mesmo binário roda no
   servidor e nos apps desktop.
3. **Vem com um teste Go dentro do próprio patch**, no pacote do Syncthing que ele toca, e esse
   teste falha sem a mudança. É o que o `--check` roda.

Não merece patch o que o nosso lado resolve sozinho. Exemplo: `server/sync/versionarchive.go`
reimplementa a convenção `.stversions` porque o versionador nativo só age no lado que recebe um
pull — mas as escritas que ele cobre vêm da **nossa API HTTP**, que não passa pelo Syncthing em
momento nenhum. Patch nenhum alcançaria.

## Ao trocar a versão do Syncthing

Substituir a pasta inteira por outra tag, conferir **cada** patch, atualizar `BASE_VERSION` e
rodar `--check`. O build falha se um patch não aplicar; o `--check` falha também se ele aplicar
mas tiver parado de funcionar.

**Nunca** aplicar um patch com `git -C third_party/syncthing apply`: dentro do nosso repositório o
git lê os caminhos a partir da raiz e **pula o patch sem erro** (`Skipped patch`, saída 0) — foi
assim que um `syncthing.exe` saiu sem a correção. Fora do git, patch que não bate dá erro.

## Os patches

### `0001-renameorcopy-undo-copy-when-remove-fails.patch`

**Corrige**: `osutil.RenameOrCopy` copiava o arquivo para o destino e, se não conseguisse apagar o
original (pasta com sticky bit + arquivo de outro usuário), devolvia o erro deixando a cópia para
trás. Cada nova tentativa deixava mais uma cópia em `.stversions`, sem limite — reproduzido ao
vivo em 2026-10-14.

**Por que não dá de fora**: é uma função interna de filesystem, chamada no meio do pull; o nosso
lado só veria o resultado (uma pasta de versões crescendo sem parar) e limpar isso trataria o
sintoma, não a causa.

**Guarda**: `TestRenameOrCopyLeavesNoCopyWhenTheOriginalCannotBeRemoved`, em
`lib/osutil/osutil_test.go`, acrescentado pelo próprio patch.

### `0002-per-file-incoming-quota.patch`

**Corrige**: o que chega pelo Syncthing não passava pela cota da aplicação. O contorno era segurar
a pasta inteira como `sendonly` (`server/sync/quotamonitor.go`) quando o que faltava baixar não
cabia — tudo ou nada: **um arquivo grande travava os pequenos**, e com a pasta segurada as
exclusões vindas dos aparelhos deixavam de se aplicar, o que obrigou a reimplementá-las à mão.

O patch dá à pasta um orçamento (`maxIncomingBytes`) que o servidor atualiza de fora, e o laço do
puller recusa **arquivo a arquivo** o que não couber no que sobra. `0` (o padrão) é sem orçamento.

**Por que não dá de fora**: o ponto de decisão é o `continue` do laço do puller
(`lib/model/folder_sendrecv.go`), dentro do pull. De fora só dá para mexer no tipo da pasta
inteira — que é exatamente o contorno que isto substitui.

**Duas armadilhas que valem saber**:

- O campo é `restart:"false"`. Sem isso toda atualização do orçamento reiniciaria a pasta. Em
  troca, o objeto da pasta em execução **não** recebe o valor novo (só `restartFolder` troca a
  config embutida) — por isso o puller lê o orçamento ao vivo do `config.Wrapper`, uma vez por
  iteração.
- `PUT /rest/config/folders/{id}` parte do **folder padrão** e sobrescreve tudo que não vier no
  corpo (`lib/api/confighandler.go`); só o `PATCH` mescla sobre a pasta atual. O servidor usa
  `PATCH`.

**Guardas**: `TestCheckIncomingQuota` (`lib/config`) e
`TestPullSkipsOnlyWhatDoesNotFitTheIncomingQuota` (`lib/model`, dirige o puller de verdade e exige
que o pequeno baixe e o grande não). Os dois falham sem a correção.

### `0003-read-only-devices.patch`

**Corrige**: "Pode ver" só valia porque o nosso app registra a pasta como `receiveonly`. Com um
Syncthing comum pareado, o convidado alterava e apagava os arquivos do dono.

Cada aparelho de uma pasta ganha `readOnly` (o servidor grava em `Service.SetFolderGuests`). O
índice que ele manda é filtrado na chegada: arquivo cuja versão o servidor não tem (nem teve) é
gravado como inválido e com versão vazia, como uma pasta `receiveonly` anuncia as próprias mudanças,
e nunca vira a versão da pasta. `false` (o padrão) é o comportamento original.

**Por que não dá de fora**: quem aceita ou não o índice de um aparelho é o `lib/model`; de fora só
existe o tipo da pasta inteira.

**Limite**: o que o convidado mudou enquanto só podia ver fica recusado mesmo se ele passar a
"Pode editar"; vale o que mudar dali em diante.

**Guardas**: `TestReadOnlyDeviceChangesAreRefused` (`lib/model`) e, com três Syncthing reais,
`TestSharedFolderSyncsWithTheGuestsDevice` (`server/sync`).
