# File Browser Sync

**Português** · [English](README.en.md) · [Novidades](CHANGELOG.md) · [Segurança](SECURITY.md)

O seu próprio servidor de arquivos, em casa ou num servidor alugado: abra seus
arquivos pelo navegador e mantenha pastas do computador e do celular
sincronizadas com ele. Faz duas coisas — **gerenciar arquivos e mantê-los
sincronizados** — e procura fazer as duas bem, gastando pouca memória e CPU.

Construído sobre dois projetos de código aberto: o
[File Browser](https://github.com/filebrowser/filebrowser), base do servidor e da
interface web, e o [Syncthing](https://github.com/syncthing/syncthing), o motor
de sincronização. Créditos e licenças em [Origem e licenças](#origem-e-licenças).

- **Seus arquivos continuam sendo arquivos.** Ficam em pastas comuns nos seus
  discos, nunca dentro de um banco de dados. As mesmas pastas podem ser
  compartilhadas por Samba, copiadas por qualquer ferramenta de backup ou usadas
  por outros programas ao mesmo tempo.
- **A web** permite navegar, enviar, visualizar, buscar e compartilhar — com
  pessoas do mesmo servidor ou por link público.
- **O app do computador** (Windows e Linux) mantém as pastas que você escolher
  sincronizadas nos dois sentidos, em segundo plano, enviando só as partes do
  arquivo que mudaram.
- **O app do Android** sincroniza **qualquer pasta do celular que você
  escolher**, nos dois sentidos — não só a câmera —, inclusive arquivos grandes,
  que continuam de onde pararam.
- **Nada se perde por engano:** excluir vai para a Lixeira, sobrescrever guarda a
  versão anterior, e um disco que some pausa a sincronização em vez de ser lido
  como "apagaram tudo".
- **Um contêiner só** roda tudo: a web, a API e o motor de sincronização.

**Situação: 1.0.** Em uso diário num servidor doméstico, com clientes Windows,
Linux e Android. É um projeto pequeno: mantenha uma cópia dos seus arquivos fora dele
(veja *Backups* abaixo) e relate problemas pelas issues. Falhas de segurança:
veja [SECURITY.md](SECURITY.md).

---

## Como funciona

```
┌──────────────────────────────────────────────────────────────────┐
│  Servidor — um único container                                   │
│                                                                  │
│   filebrowser (Go + bbolt)  ──►  Syncthing (sidecar oculto)      │
│   web, API, cotas, versões       API REST num socket unix        │
│                 │                                                │
│                 └──►  arquivos reais em /srv (discos em /mnt)    │
└──────────────────────────────────────────────────────────────────┘
        ▲                      ▲                        ▲
        │ HTTP                 │ Syncthing (P2P)        │ HTTP
     navegador             app desktop               app Android
     (Vue 3)          (Flutter + Syncthing local)  (Flutter, polling)
```

O **Syncthing** é o motor de sincronização, e fica fora de vista: nunca é
importado como biblioteca, sempre roda como subprocesso atrás da API REST local
dele. Nada do vocabulário dele (dispositivos, IDs de pasta, índices) chega ao
usuário — o produto traduz tudo para pastas, dispositivos, progresso e
conflitos próprios.

O **app desktop** roda o seu próprio Syncthing e sincroniza de verdade, P2P com
o servidor. O **app Android** não roda Syncthing: sincroniza pela API do próprio
produto (upload e polling, comparando snapshots), com o mesmo modelo de pastas e
os mesmos modos.

## Recursos

**Arquivos (web)** — navegar, enviar (retomável, via tus), buscar,
pré-visualizar. Links públicos com senha. Compartilhar uma pasta ou um arquivo
**com pessoas e grupos**: o que compartilham com você aparece entre os seus
próprios arquivos como uma pasta comum, e conta na cota de quem compartilhou.

**Sincronização** — pastas em três modos (bidirecional, somente envio, somente
recepção). O pareamento de dispositivo usa um código opaco de curta duração: o
Device ID real nunca é exposto. Progresso real de transferência, resolução de
conflitos, "não baixar neste computador" por subpasta e **arquivos sob demanda**
(só o que você abrir é baixado).

**Versões e Lixeira** — toda exclusão vai para a Lixeira, inclusive fora de
pastas sincronizadas. Quanto se guarda é política do administrador (por arquivo,
por idade, por bytes, por porcentagem da cota), não da pasta. Toda escrita
destrutiva pela API arquiva antes — e falha em vez de sobrescrever algo que não
conseguiu versionar.

**Cotas** — por usuário, aplicadas na aplicação e nunca pelo sistema de
arquivos. O que chega pelo Syncthing é conferido **arquivo por arquivo antes de
baixar**: o que não couber é recusado, em vez de estourar a cota e reclamar
depois.

**Administração** — usuários, grupos, cotas, retenção, auditoria de toda mutação
de sincronização, alertas de disco desmontado e **backup automático** diário (o
banco, a identidade do Syncthing e as configurações, com rotação — **não** os
arquivos dos usuários, que ficam nos discos e precisam de uma cópia à parte).

**Apps** — desktop para Windows e Linux (ícone na área de notificação, segue
sincronizando com a janela fechada, inicia com o sistema, Syncthing embutido,
aviso e instalação de versão nova) e Android (pastas do aparelho — ele
sincroniza pastas, e só). O próprio servidor entrega os instaladores, na tela
Dispositivos.

**Proteções contra perda** — uma pasta sem o marcador `.stfolder` (um disco
externo que sumiu) é pausada em vez de interpretada como "apagaram tudo"; o
monitor de disco registra e avisa o administrador.

## Rodando o servidor

Só o Docker é necessário. O `compose.yaml` usa a imagem pronta do Docker Hub
([`brunoamaral507/file-browser-sync`](https://hub.docker.com/r/brunoamaral507/file-browser-sync),
linux/amd64):

```bash
docker compose up -d
docker compose logs -f
```

**Para compilar você mesmo** em vez de baixar, a partir desta pasta:
`docker build -t brunoamaral507/file-browser-sync:1.0.17 .` e depois
`docker compose up -d` (cerca de 3 minutos na primeira vez; o frontend, o
backend e o Syncthing são compilados dentro do Docker, com versões fixadas —
Node 24, Go 1.26).

**Para atualizar:** troque a versão na linha `image:` do `compose.yaml` e rode
`docker compose pull && docker compose up -d`.

A interface fica em **http://127.0.0.1:8880** (ou no endereço da máquina na
sua rede).

**Primeiro acesso:** a primeira inicialização cria a conta `admin` com uma senha
aleatória e a mostra uma vez no log (`docker compose logs | grep -i password`).
Troque-a pela web logo em seguida. Para escolher usuário e senha, preencha
`FB_USERNAME`/`FB_PASSWORD` no `compose.yaml` *antes* da primeira vez (mínimo
de 12 caracteres; depois disso eles são ignorados).

Tudo o que o servidor guarda vive em pastas comuns sob `./data`: as
configurações, o banco com a identidade do Syncthing e os arquivos dos usuários.
Aponte qualquer uma delas para um disco externo editando o lado esquerdo do
mount no `compose.yaml` (`/mnt/fotos:/srv`, por exemplo), e ajuste o `TZ` ali
para o fuso dos seus computadores — as versões antigas e as cópias de conflito
são nomeadas pela hora local, então um fuso diferente gera dois nomes para a
mesma versão.

Essas pastas precisam ser graváveis pelo UID 1000, o usuário com que a imagem
roda. Isso já vale quando você faz o deploy com a primeira conta da máquina;
caso contrário, rode `sudo chown -R 1000:1000 data` uma vez.

### Backups

O servidor faz backup de si mesmo todo dia em `./backups`: o banco, a
identidade do Syncthing e as configurações. **Não os arquivos dos usuários**:
eles ficam nos seus discos e precisam de uma cópia própria (outro disco, outra
máquina). Aponte `./backups` para **outro** disco também — backup no disco que
falhou não é backup. Versões e Lixeira protegem contra engano, não contra disco
que morre.

### Colocando na internet

Exponha **só por HTTPS**, por um proxy reverso (Nginx Proxy Manager, Caddy,
Traefik) ou um túnel (Cloudflare Tunnel). Depois:

- Preencha `FB_TRUSTED_PROXIES` no `compose.yaml` com o endereço do proxy. Sem
  isso todo visitante parece ser o proxy, e o limite de tentativas de login vira
  um balde só, dividido por todo mundo.
- A sincronização não precisa de mais nada: quando a porta de sync (22000) não
  é alcançável, o app do computador leva a conexão de sincronização por dentro
  do mesmo endereço HTTPS. Abrir a 22000 no roteador é opcional (direto é um
  pouco mais rápido), e o Android nunca precisa dela: ele só fala HTTPS.
- Os apps nunca caem sozinhos para `http://` puro com um servidor fora da sua
  rede, e avisam se você digitar `http://` para um.
- Deixe o cadastro desligado (o padrão), a menos que queira desconhecidos
  criando contas, e o executor de comandos também desligado (o padrão).

## Instalando os apps

O servidor oferece os instaladores na página **Dispositivos**, e os apps
procuram versão nova ali: eles nunca falam com nada além do seu servidor. Para
preencher essa página, baixe os instaladores da página **Releases** deste
repositório para `dist/apps/`, ao lado do `compose.yaml` (não precisa
reiniciar):

| App | Arquivo |
|---|---|
| Android | `file-browser-sync-<versão>.apk` |
| Windows | `File-Browser-Sync-<versão>-setup.exe` |
| Linux | `file-browser-sync_<versão>_amd64.deb` ou `File-Browser-Sync-<versão>-x86_64.AppImage` |

No Android, permita instalar pelo navegador ou gerenciador de arquivos quando
ele pedir e depois "Acesso a todos os arquivos" para as pastas que sincronizar.
No Windows o instalador é por usuário e não pede administrador. As versões
seguintes aparecem dentro dos apps, a um toque.

## Os apps

Um workspace Flutter em `apps/` (workspace nativo do Dart, sem Melos): os
`packages/` compartilhados mais `apps/desktop` (Windows e Linux) e `apps/mobile`
(Android).

```bash
# o binário do Syncthing que o app desktop embute
scripts/build-syncthing.sh                      # Linux
powershell -File scripts\build-syncthing.ps1    # Windows (compila num container Go)

# pacotes
scripts/package-linux.sh                        # .deb
scripts/package-linux-appimage.sh               # AppImage
powershell -File scripts\package-windows.ps1    # instalador .exe (Inno Setup)
cd apps/apps/mobile && flutter build apk --release

scripts/publish-apps.sh                         # publica em dist/apps (servido em /api/apps/)
```

Uma dependência de sistema para o app desktop, por causa do chaveiro:
`libsecret-1-dev` no Linux, o componente **ATL** do Visual Studio no Windows.

Os testes de integração falam com um servidor real, não com um mock, então são
pulados por padrão. Para rodá-los, aponte `FB_TEST_USER` e `FB_TEST_PASSWORD`
para uma conta num servidor em `localhost:8880` e passe `--run-skipped`.

## Estrutura do repositório

```
server/             o servidor (Go + Vue 3), derivado do File Browser — a web, a
                    API e os módulos deste produto: sync/, syncthingmgr/,
                    quota/, grants/, groups/, sharing/, retention/, backup/
third_party/
  syncthing/        o código do Syncthing na tag v2.1.7, sem alterações
patches/syncthing/  nossas correções no Syncthing, aplicadas só na compilação
apps/               o workspace Flutter: desktop (Windows/Linux) e Android
design/tokens/      a fonte única da paleta (gera o CSS da web e o Dart dos apps)
scripts/            build dos binários, empacotamento, publicação, restauração
docs/               arquitetura, roadmap e uma decisão por arquivo em
                    docs/decisoes/
Dockerfile          compila tudo (frontend → backend → Syncthing → runtime)
compose.yaml        o servidor completo
```

Documentação: `docs/arquitetura.md` (o mapa geral), `docs/roadmap.md` (fases e
critérios de aceite), `docs/decisoes/` (contexto → decisão → por quê → o que foi
descartado), mais `docs/PRODUCT.md`, `docs/DESIGN.md` e
`docs/PADROES_DO_PROJETO.md`. Esses documentos são em português, como a interface
do produto; o código e os comentários dele são em inglês.

## Origem e licenças

Este é um projeto independente: a compilação não busca nada nos repositórios de
onde ele partiu, e as versões novas deles só chegam aqui se trouxermos de
propósito. Mas ele contém código deles, de propósito — os detalhes estão no
`NOTICE`:

- **`server/`** é derivado do
  [File Browser](https://github.com/filebrowser/filebrowser) (**Apache-2.0**, ver
  `server/LICENSE`), partindo do estado dele de julho de 2026. As
  modificações são substanciais: todos os módulos de sincronização, cotas,
  versionamento, compartilhamento e grupos, além do reskin da interface.
- **`third_party/syncthing/`** é o [Syncthing](https://github.com/syncthing/syncthing)
  na tag `v2.1.7`, **sem alterações** (**MPL-2.0**, ver
  `third_party/syncthing/LICENSE`), guardado como cópia fixa. As
  correções nossas vivem fora dele, como patches em `patches/syncthing/`,
  aplicados apenas durante a compilação — o binário gerado se identifica como
  `v2.1.7+fbsync<N>g<hash>` (N patches, e quais — o hash cobre o conteúdo deles).
  Ver `patches/syncthing/README.md`.
- Todo o resto (os apps Flutter, os scripts, a documentação, os design tokens) é
  código próprio deste projeto, sob a **Apache-2.0** do `LICENSE` da raiz — a
  mesma licença do filebrowser, para o repositório inteiro responder a uma única
  licença permissiva. Os arquivos em `third_party/syncthing/` mantêm a MPL-2.0 deles, como
  essa licença exige.

"Levia" era o nome placeholder deste projeto antes de "File Browser Sync". Todos
os identificadores públicos deixaram de usá-lo: os pacotes Dart são
`fbsync_desktop` e `fbsync_mobile`, o binário e o pacote `.deb` são
`fbsync_desktop` e `fbsync-desktop`, e a identidade do app no Windows e no
Android é `io.github.brunoamaral507.filebrowsersync`. O que ainda carrega a
abreviação antiga é interno e invisível: os pacotes compartilhados `lv_ui`,
`lv_api_client` e `lv_sync_engine`, e o prefixo de classe `Lv*`.

---

## Feito com auxílio de IA

Este projeto foi construído com a ajuda do **Claude Opus 5.5**, o modelo de IA
da Anthropic, usado no desenho da arquitetura, na implementação, nos testes e na
documentação. As decisões de produto, os testes no uso real e a revisão final
são humanos.
