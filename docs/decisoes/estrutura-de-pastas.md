# Estrutura de pastas: `server/` e `third_party/syncthing/`

> **Status: decidido em 2026-10-27.** Antes as pastas eram `filebrowser/` e
> `syncthing/` na raiz, com nome e aparência dos repositórios de terceiros.

## Contexto

As duas pastas vieram dos repositórios originais, primeiro como clones e depois
como submodules. Depois viraram cópias comuns dentro do nosso Git, mas ainda
carregavam os nomes e o "meta" de lá, o que escondia o que elas são de fato:

- **`filebrowser/` é o produto**, não uma referência. Dentro dela vivem ~10.700
  linhas de Go nossas (`sync/`, `syncthingmgr/`, `quota/`, `backup/`, `grants/`,
  `groups/`, `sharing/`, `retention/`), mais as telas Vue de sincronização. E o
  **File Browser original foi arquivado em 2026-09-01**: não haverá mais versões
  nem correções, então não há upstream de onde atualizar.
- **`syncthing/` é o motor**: o código-fonte na tag `v2.1.7`, intocado. Dele sai
  o binário que o servidor roda como sidecar e que o app desktop embute.

## Decisão

O projeto é **independente**: a compilação usa só o que está no repositório e
não busca nada nos repositórios do File Browser nem do Syncthing. Os créditos
ficam no `NOTICE` da raiz, que também vai para `/licenses` na imagem.

| Antes | Agora | O que é |
|---|---|---|
| `filebrowser/` | `server/` | O nosso servidor e a web, derivados do File Browser (Apache-2.0) |
| `syncthing/` | `third_party/syncthing/` | Syncthing `v2.1.7`, cópia fixa e intocada (MPL-2.0) |

- **`server/` foi limpo** do que era do projeto original e não serve aqui:
  `.github/`, `docs/`, `branding/`, `CHANGELOG.md`, `CONTRIBUTING.md`,
  `CODE-OF-CONDUCT.md`, `SECURITY.md`, `README.md` (que anunciava o arquivamento),
  `Taskfile.yml`, `.goreleaser.yml`, `.versionrc`, `transifex.yml`, os
  `Dockerfile`s, `.dockerignore` e `docker/s6/`. **Ficam** o `LICENSE` (exigido
  pela Apache-2.0), `docker/common`, `docker/alpine` (usados pelo `Dockerfile`),
  `.gitignore`, `.golangci.yml` e `compose.yaml`.
- **`third_party/syncthing/` não foi limpo**, só perdeu a `.github/`. Os motivos:
  - o build precisa da `gui/`, da qual sai o `lib/api/auto/gui.files.go`;
  - os patches de `patches/syncthing/` foram feitos contra a árvore exata;
  - trocar de versão um dia deve continuar sendo "substituir a pasta".
- **Atualizar o Syncthing é decisão nossa e manual**: substituir a pasta por
  outra tag, conferir se cada patch ainda aplica e é necessário, e atualizar
  `patches/syncthing/BASE_VERSION`. Versão nova no GitHub nunca chega sozinha.
- **O `JSON.sh`** (usado pelo `healthcheck.sh`), que o `Dockerfile` baixava do
  GitHub, passou a ser um arquivo do repositório (`server/docker/alpine/JSON.sh`).
- O que ainda vem da internet no build são só as dependências Go/npm, travadas
  pelo `go.sum` e pelo `pnpm-lock.yaml`, e as imagens base do Docker.

## Por quê

- **`third_party/`** diz que é código de terceiros, com licença própria; **`server/`**
  diz que é nosso. Uma pasta `src/` com as duas juntas apagaria justamente essa
  diferença.
- Manter `server/` na raiz preserva a profundidade: os caminhos relativos dos
  testes Go (`../../dist/syncthing`) e o `include: ../compose.yaml` não mudaram.

## Armadilha corrigida junto

Com `syncthing/` dentro do nosso Git, o `scripts/build-syncthing.sh` antigo
rodava `git -C syncthing apply`. Dentro de um repositório, o git lê os caminhos
do patch a partir da **raiz** e pula os que caem fora do diretório atual:
`Skipped patch 'lib/osutil/osutil.go'`, **saída 0**. O binário saía como
`+fbsync1` **sem a correção**; o `syncthing.exe` de 2026-10-27 09:33 provavelmente
saiu assim.

Agora o script faz como o `Dockerfile`: copia `third_party/syncthing/` para um
diretório temporário fora de qualquer repositório, aplica os patches lá
(`git apply --check` e depois `git apply`) e compila. Fora de um repositório, um
patch que não bate **dá erro**. A pasta do repositório nunca é tocada.

## Descartado

- **`src/server` + `src/syncthing`**: mistura o nosso código com o de terceiros.
- **Baixar o Syncthing na hora do build**: tiraria 22 MB do repositório, mas
  faria o projeto depender do repositório deles, o oposto de independente.
- **Aplicar o patch direto na cópia**: funcionaria, mas uma troca de versão
  apagaria a correção em silêncio. Como arquivo separado, o build avisa.

## Módulo Go (feito em 2026-10-27, logo depois)

O módulo deixou de se chamar `github.com/filebrowser/filebrowser/v2` e passou a
ser `github.com/brunoamaral507/file-browser-sync/server` — a mesma conta dos
identificadores dos apps (`io.github.brunoamaral507.filebrowsersync`). Troca
mecânica em todos os imports, mais o `-X …/version.Version` do `Dockerfile`.
