# Decisão: como forkar o filebrowser e integrar o Syncthing

## Syncthing: subprocesso + REST local, não biblioteca Go

**Contexto**: o produto precisa de sincronização de arquivos real (delta-sync, resolução de
conflito, transporte P2P), e não vale a pena reimplementar isso do zero. O Syncthing resolve isso
de forma madura, em Go — mesma linguagem do fork.

**Decisão**: rodar o Syncthing como processo separado (subprocesso gerenciado pelo backend),
falando com ele só pela REST API local dele (`/rest/*`), nunca importando `lib/config`,
`lib/model`, `lib/api` etc. como dependência Go direta.

**Por quê**: esses pacotes internos são feitos para uso exclusivo do próprio `cmd/syncthing`, sem
contrato de estabilidade entre versões menores. Embutir no mesmo binário/processo do backend
significaria compartilhar memória e domínio de falha com o motor de sync — um panic ali derrubaria
a API de arquivos junto, o que viola o requisito de "Syncthing nunca expõe/nunca derruba o resto".
O modelo de sidecar é exatamente o que a própria GUI oficial do Syncthing usa.

**O que foi descartado**:
- Importar `lib/*` como biblioteca Go linkada no mesmo processo — descartado pelos motivos acima.
- Instalar Syncthing como pacote do SO (apt/scoop) — descartado porque gera deriva de versão entre
  o que está instalado no SO do usuário e o que o backend espera, e reintroduz um passo manual de
  instalação que o produto quer eliminar.

## Binário do Syncthing: compilado da fonte, não baixado pronto

**Contexto**: o usuário já clonou o código-fonte completo do Syncthing (`third_party/syncthing/`) dentro do
projeto.

**Decisão**: compilar o binário a partir dessa fonte, pinado numa tag de release estável
(`v2.1.3` no momento desta decisão), via `scripts/build-syncthing.sh`, em vez de baixar o binário
pré-compilado do GitHub Releases.

**Por quê**: já que o código-fonte está disponível localmente, compilar da fonte dá controle total
sobre a versão exata e elimina a dependência de rede/confiança num binário de terceiros em tempo de
build. A pasta em si nunca é editada: o que corrigimos nela vira patch aplicado numa cópia
temporária na hora de compilar — ver a seção seguinte.

## Patches nossos no Syncthing: permitidos, com regra

**Contexto**: até 2026-11-03 a postura era "`third_party/syncthing/` nunca é modificada", com uma
única exceção aberta em 2026-10-14 para um defeito real do v2.1.3 (`patches/syncthing/0001-*`,
`RenameOrCopy` deixando uma cópia quando não conseguia apagar o original). A consequência da
postura: ~2.500 linhas nossas existem para contornar o que o Syncthing não deixa fazer, e o
contorno mais caro — segurar a pasta inteira como `sendonly` quando a cota do dono enche
(`server/sync/quotamonitor.go`) — entrega um comportamento **pior** do que o pretendido, porque um
arquivo grande trava os pequenos e foi preciso reimplementar a exclusão de arquivos à mão.

**Decisão (2026-11-03)**: o Syncthing passa a ser código nosso, corrigível como qualquer outro,
pelo mesmo mecanismo de patch. A exceção vira regra, com três condições — um patch só se
justifica quando (1) **não dá para fazer de fora**, nem por configuração nem pela REST API nem no
nosso código; (2) **o enxerto é num ponto único** e o binário sem a nossa configuração se comporta
como o original (o mesmo binário roda no servidor e nos apps); e (3) **vem com um teste Go dentro
do próprio patch**, que falha sem a correção. Detalhes e a lista dos patches:
`patches/syncthing/README.md`.

**Por quê**: a condição (1) é o que impede o conjunto de inchar — ela já pagou por si: o problema
de "o Syncthing roda como dois processos", que custou ≈15 mil "Failed to acquire lock" em
produção, parecia exigir patch e era a variável de ambiente `STMONITORED`. A (2) mantém um binário
só para os três sistemas. A (3) é a diferença entre um patch que aplica e um patch que funciona:
`git apply --check` não nota que uma correção parou de surtir efeito, e
`scripts/build-syncthing.sh --check` roda os testes dos pacotes que os patches tocam justamente
para isso.

**Isto não reabre a decisão acima**: o Syncthing continua sendo **subprocesso com REST local**,
nunca biblioteca Go importada. São duas decisões diferentes, e só a segunda mudou.

**Primeiro uso da regra (2026-11-06)**: `0002-per-file-incoming-quota.patch` fecha exatamente o
contorno citado acima. O Syncthing ganha um orçamento por pasta (`maxIncomingBytes`) que o
servidor atualiza, e o laço do puller recusa **arquivo a arquivo** o que não couber. Com isso
saíram do `server/sync/quotamonitor.go` o `checkIncoming` (segurar a pasta antes de baixar), o
`fitsIncoming` e o campo `QuotaIncomingBytes` com a mensagem dele na web e no desktop — o
"um arquivo grande trava os pequenos" deixou de existir.

**O que ficou de propósito**: a trava por cota cheia (`QuotaHeld`) e o `ApplyHeldDeletions`
continuam, agora como rede de segurança e não como o caminho normal. O orçamento é por pasta e
cada pasta do dono recebe o resto inteiro da cota, então duas pastas podem, juntas, passar um
pouco — a trava corrige em até um minuto, e a escrita pela web/API continua exata. Dividir o
resto entre as pastas seria pior: com cinco pastas, nenhuma receberia um arquivo maior que um
quinto do espaço livre.

**O que foi descartado**: editar `third_party/syncthing/` direto (a mudança se perderia ou
conflitaria em silêncio numa atualização, e não haveria como revisar o que é nosso); e manter a
proibição, reescrevendo o motor de sincronização do zero (em Rust, por exemplo) para ter controle
total — estimado em 115 a 190 sessões de trabalho contra ~30 mil linhas de Go maduro, para voltar
ao que já funciona.

## `server/` e `third_party/syncthing/`: cópias independentes (antes, git submodules)

**Histórico**: os dois começaram como clones locais registrados como **git submodules**, com
`server/` (então `filebrowser/`) recebendo atualizações por `git fetch upstream && git merge`.

**Decisão atual (2026-10-27)**: as duas viraram pastas comuns do repositório, sem submodule nem
remote `upstream` — o projeto é independente. Motivos: o File Browser original foi arquivado
(2026-09-01), então não há mais de onde atualizar; e o Syncthing é usado numa versão fixa, trocada
só quando decidirmos. Ver `docs/decisoes/estrutura-de-pastas.md`.

## Cota por usuário: aplicação, não filesystem

**Contexto**: os dados vivem em discos externos montados em `/mnt`, com formatos variados
conforme o disco.

**Decisão**: cota aplicada em nível de aplicação (pacote `server/quota/`), reaproveitando o
cálculo de uso que o filebrowser já expõe em `/api/usage`.

**Por quê**: cota nativa de filesystem (XFS project quota, ext4 usrquota) exige configuração
específica por disco/mount que não é garantida em discos externos diversos — cota de aplicação
funciona igual independente do filesystem por baixo.

## Folder ID do Syncthing: exposto ao dono, ao contrário do Device ID

**Contexto**: o plano original tratava "Folder ID" e "Device ID" do Syncthing como o mesmo tipo de
dado interno, redigindo os dois de toda resposta de API. Ao implementar o app desktop (Fase 3) e o
pacote `lv_sync_engine`, ficou claro que isso quebra a funcionalidade: pra sincronizar de verdade,
o Syncthing local do app precisa registrar uma pasta usando o **mesmo Folder ID** que o servidor
usa (Syncthing casa pastas entre dispositivos pelo ID, não por label/path) — sem esse valor, o app
cliente não tem como configurar sync nenhum.

**Decisão**: `SyncFolder.STFolderID` (campo `stFolderId`) passa a ser exposto normalmente pro dono
autenticado da pasta. `DeviceLink.STDeviceID` continua redigido — esse caso é diferente porque tem
motivo de segurança real: o Device ID de um dispositivo pareado só deveria circular na troca
servidor-a-servidor do pareamento (`Service.PairDevice`), não em toda resposta de API.

**Por quê**: saber o Folder ID da própria pasta não dá nenhuma capacidade que o dono já não tenha
através dessa mesma API autenticada — não é segredo, é só um identificador técnico. Esconder ele
não protegia nada e impedia o caso de uso real. Redigir por redigir, sem um motivo de segurança
concreto, é fricção sem benefício.

## Topologia de sincronização: hub-and-spoke (servidor no centro), não malha P2P nativa do Syncthing

**Contexto**: o Syncthing nativamente permite qualquer dispositivo se conectar diretamente a
qualquer outro (malha P2P completa) — dois notebooks do mesmo usuário podem sincronizar entre si
sem nenhum servidor no meio. Ficou a dúvida se o produto deveria seguir esse padrão nativo, ou se
deveria se comportar como o Nextcloud, onde os dispositivos do usuário só sincronizam contra o
servidor, nunca diretamente entre si.

**Decisão**: o produto já segue o modelo Nextcloud (cliente-servidor/hub-and-spoke), mesmo usando
o protocolo Syncthing de verdade por baixo. Confirmado lendo o código existente, não é algo a
implementar — já é assim: `sync.Service.PairDevice` → `shareFolderWithDevice`
(`server/sync/service.go`) só configura o Syncthing **do servidor** pra conhecer cada
dispositivo pareado; o servidor nunca apresenta um dispositivo do usuário a outro dispositivo do
mesmo usuário. Do lado do app, `SyncCoordinator` (`apps/apps/desktop/lib/src/sync/sync_coordinator.dart:78`)
só adiciona **um único peer** ao Syncthing local dele: `addDevice(deviceId: serverDeviceId, name:
'Servidor')`. Dois dispositivos do mesmo usuário nunca ficam sabendo um do outro — cada um só
enxerga o servidor.

**Completado em 2026-11-07**: a topologia era hub-and-spoke, mas o *encontro* não era — o peer
era registrado **sem endereço** (`addresses: ["dynamic"]`), então achar o servidor dependia de
broadcast na rede local, dos servidores públicos de descoberta do Syncthing ou de um relay
público. Nenhum dos três atravessa NAT sozinho, e os dois últimos entregam o Device ID e o
tráfego a terceiro. Agora `GET /api/sync/server-device` devolve também a porta de escuta do
servidor (`syncPort`, lida da configuração do próprio Syncthing — `stAPI.listenPort`), o app
monta `tcp://<host da API>:<porta>` e grava com `setDeviceAddresses` **em todo início**, não só
no pareamento, para alcançar quem pareou antes disto existir. O `"dynamic"` fica na frente: numa
LAN onde o servidor responde por outro endereço, a descoberta ainda resolve. Servidor velho que
não devolve a porta deixa a lista como era.

**Completado em 2026-11-08** — as três peças que faltavam para o hub-and-spoke valer de verdade:

- **O servidor não fala mais com infraestrutura de terceiros** (`Service.EnsureEngineOptions`,
  aplicada em todo boot): `globalAnnounceEnabled`, `relaysEnabled` e (desde 2026-11-29)
  `natEnabled` **desligados** — este último é o que para o STUN, que consultava servidores
  públicos, e leva junto o UPnP/NAT-PMP, mais
  `crashReportingEnabled: false` e `urAccepted: -1` (estes dois sempre, de qualquer forma).
  Com o endereço do servidor conhecido por todo cliente, a descoberta global e os relays
  públicos deixaram de ser *como os dois se encontram* e sobraram só como um jeito de o Device
  ID, os endereços e — num relay — cada byte de arquivo passarem por máquinas que ninguém aqui
  opera. **O custo é real e tem nome**: uma instalação cuja porta de sync não é alcançável de
  fora sincroniza hoje *por causa* desses servidores, e sem eles perde a sincronização remota
  inteira. Daí o `FB_SYNC_PUBLIC_SERVERS=true`, a saída para esse caso. A descoberta **local**
  fica ligada: é broadcast de LAN, não envolve ninguém, e é o que ainda acha o servidor numa
  rede onde o endereço publicado não é o que funciona.
- **A porta do servidor é configurável** (`FB_SYNC_PORT`, flag `syncPort`): o `compose.yaml`
  interpola a mesma variável nas duas portas publicadas e no ajuste do servidor, porque o app
  lê a porta da configuração do servidor e disca nela — publicar no host uma porta diferente da
  de dentro mandaria todo aparelho para uma porta onde nada atende. É também o que permite 443
  (ver a seção de ALPN abaixo) e o que resolve uma máquina de desenvolvimento que já tem um
  Syncthing seu na 22000.
- **O endereço de sync pode ser outro que o da web** (`FB_SYNC_ADDRESS`, flag `syncAddress`,
  desde 2026-11-27): até então o app montava o endereço com **o host que a pessoa digitou no
  login** e a porta que o servidor informa (`SyncApi.serverDevice`) — certo numa LAN e atrás de
  um proxy reverso na mesma máquina, e **errado sempre que o que está na frente da API fala HTTP
  e mais nada**. Foi o que apareceu no primeiro servidor real: com o domínio atrás do proxy do
  Cloudflare, `fbsync.<dominio>` resolve para o anycast do Cloudflare, que não transporta a 22000
  (protocolo próprio do Syncthing, não HTTP) — o aparelho discava um host que nunca responde e,
  com a descoberta global e os relays desligados por decisão acima, **os dois lados nunca se
  encontravam, sem um erro na tela**. Agora o servidor **diz** onde discar e o app usa o que ele
  disse; vazio (o padrão) mantém o comportamento antigo, então servidor velho com app novo e app
  velho com servidor novo continuam funcionando. Host puro ganha a porta configurada;
  `host:porta` e `tcp://host:porta` valem como escritos, porque aí quem implanta sabe de um
  redirecionamento que nós não temos como saber. Na prática é **um segundo nome para o mesmo
  servidor**, apontado direto nele (no Cloudflare, registro DNS-only — a nuvem cinza).
- **O app desktop não disputa mais a 22000** (`SyncthingLocalEngine.applyPrivateNetworking`):
  `listenAddresses: ["tcp://0.0.0.0:0", "quic://0.0.0.0:0"]` — porta livre dada pelo sistema.
  Nada depende do número: este lado sempre disca o servidor, e a descoberta local anuncia a
  porta que saiu. O defeito era visível: com um Syncthing comum instalado na mesma máquina,
  o nosso subia com `Failed to listen (QUIC) … 0.0.0.0:22000: bind: address already in use` e
  simplesmente não aceitava conexão de entrada. Mesmas opções de privacidade do servidor são
  aplicadas aqui.

**Achado no caminho, e corrigido** (`Service.NoticeLocalChange`): o observador de arquivos do
Syncthing **não funciona sobre bind mount do Docker Desktop** — as notificações do sistema não
atravessam para a VM Linux. Medido em 2026-11-08: arquivo enviado pela API web continuava
invisível para o Syncthing do servidor um minuto depois, com `fsWatcherEnabled: true` e sem um
único erro no log dele, e aparecia no instante em que uma varredura era pedida. Ou seja: numa
instalação em Docker Desktop, **nada feito pela web chegava aos aparelhos** até a varredura
horária. Agora toda rota que escreve arquivo (`noticingSyncWrites` em `server/http/http.go`,
as do dono e as alcançadas por compartilhamento) pede a varredura do caminho tocado
(`POST /rest/db/scan` com `sub=`, barato) depois de ter dado certo — best-effort, porque a
gravação já aconteceu e um erro aqui não pode virar erro para quem enviou. **Em Linux nativo o
observador funciona, e agora está medido** (2026-11-27, primeiro servidor real — Debian 13, bind
mount comum): arquivo escrito direto no disco, sem passar pela API e portanto sem varredura
pedida por nós, virou `LocalIndexUpdated` em **2,7 s** — o `fsWatcherDelayS: 2` mais o caminho.
Então ali o nosso aviso de varredura é rede de segurança, não a única coisa que faz a web chegar
aos aparelhos; em Docker Desktop continua sendo a única.
Guarda: o passo `marcador do novo` de `apps/apps/desktop/test/on_demand_integration_test.dart`,
que nunca tinha passado nesta máquina.

**Por quê**: é o modelo mais simples de operar e entender pro usuário final (igual Nextcloud,
que é a referência de produto), evita o servidor precisar orquestrar descoberta/NAT-traversal
entre dispositivos do cliente, e mantém o servidor como único ponto de auditoria de toda
sincronização (relevante pro requisito de "auditoria de ações de sync" do projeto). O transporte
real continua sendo o protocolo Syncthing (delta-sync, resolução de conflito, etc.) — só a
*topologia* de quem-conecta-com-quem é que é hub-and-spoke, não o transporte em si.

**O que foi descartado**: nada precisou ser descartado — não era uma escolha de implementação
pendente, era uma pergunta sobre um comportamento que a Fase 4 (pareamento de dispositivos,
`docs/roadmap.md`) já tinha implementado dessa forma sem documentar a decisão explicitamente. Fica
registrado aqui pra não reabrir essa dúvida no futuro: mudar pra malha P2P completa entre
dispositivos do mesmo usuário seria uma mudança arquitetural nova, não um ajuste incremental.

## Porta 443 para sincronização (compartilhada com HTTPS por ALPN)

**Contexto**: a porta de sync (22000 por padrão) é bloqueada em muitas redes corporativas, de
hotel e de escola, que liberam só 80 e 443. Nessas redes o aparelho não alcança o servidor, e
com os relays públicos desligados (ver acima) não há plano B. A pergunta era se dava para pôr a
sincronização na 443 sem perder a interface web, que já mora lá atrás do proxy reverso.

**Decisão**: dá, e o produto já tem a metade que lhe cabe — `FB_SYNC_PORT=443` faz o Syncthing do
servidor escutar na 443, e os aparelhos aprendem sozinhos (`GET /api/sync/server-device` devolve
`syncPort`; `TestEnsureEngineOptionsAppliesTheChosenPort` cobre justamente o 443). A outra metade
é **do proxy, não nossa**, e por isso não entra no `compose.yaml`: quem termina TLS na 443 é o
proxy reverso de cada instalação.

O que torna isso possível sem inventar nada: o Syncthing anuncia o protocolo
**`bep/1.0` via ALPN** na própria handshake TLS (`third_party/syncthing/lib/syncthing/syncthing.go:46`
e `:265`, e o lado que recebe recusa quem não negociou — `lib/connections/service.go:252`). Então
um roteador TCP que leia o ALPN separa os dois tráfegos na mesma porta, sem decifrar nada:

- `bep/1.0` → o contêiner, na porta de sync;
- `h2` / `http/1.1` → o proxy/web, como hoje.

Em Traefik isso é um `TCPRouter` com `tls.passthrough` e regra `ALPN(\`bep/1.0\`)`; em HAProxy,
um `tcp-request content accept if { req.ssl_alpn bep/1.0 }`. Nginx **não** serve: o `stream`
dele faz pré-leitura de SNI, não de ALPN.

**Duas consequências que precisam de decisão de quem instala**, e é por isso que isto fica
documentado em vez de configurado:

1. O proxy passa a precisar de `passthrough` para o ramo do sync — ele não pode terminar o TLS
   do BEP, que é mútuo (certificado de dispositivo nas duas pontas). Quem usa Nginx Proxy
   Manager como está não consegue fazer isso pela interface.
2. **QUIC não acompanha**: o ramo UDP/443 teria que ser roteado por conta própria, e o
   HTTP/3 da web disputaria a mesma porta. O caminho sensato é publicar só TCP/443 para o sync
   e deixar o QUIC na porta normal (ou sem QUIC) — o Syncthing cai para TCP sozinho.

**O que foi descartado**: fazer o nosso servidor Go ser o roteador ALPN. Ele hoje escuta uma
porta HTTP sem TLS e deixa TLS para o proxy (ver `FB_TRUSTED_PROXIES`); pôr terminação e
roteamento TLS nele significaria gerir certificado, renovação e uma segunda porta privilegiada
dentro do contêiner — tudo que o proxy reverso de cada instalação já faz melhor. Também foi
descartado **mudar a porta padrão** de 22000 para 443: a 443 só funciona com o roteador na
frente, e um padrão que exige configuração extra para funcionar é um padrão quebrado.
