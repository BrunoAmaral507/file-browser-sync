# Publicação no GitHub — Padrão de Organização

> Padrão tirado do File Browser Sync (2026-12) e escrito para servir a qualquer projeto. Os
> exemplos usam os nomes de lá; troque pelos do projeto novo. Para agentes: siga esta ordem
> e estes formatos ao preparar uma versão, e **publique só com o ok explícito do dono**.

## 1. Idiomas

- **Português é o idioma principal**, no arquivo sem sufixo; o inglês fica no irmão `.en.md`:
  `README.md` / `README.en.md`, `CHANGELOG.md` / `CHANGELOG.en.md`, `SECURITY.md` /
  `SECURITY.en.md`.
- **Linha de navegação logo abaixo do título**, idioma atual em negrito:
  - `README.md`: `**Português** · [English](README.en.md) · [Novidades](CHANGELOG.md) · [Segurança](SECURITY.md)`
  - `README.en.md`: `[Português](README.md) · **English** · [Changelog](CHANGELOG.en.md) · [Security](SECURITY.en.md)`
  - `CHANGELOG`/`SECURITY`: só o seletor de idioma (`**Português** · [English](CHANGELOG.en.md)`).
- **As duas versões mudam no mesmo commit**, com o mesmo conteúdo — tradução, não resumo.
- `docs/` só em português (como a interface do produto). Código, comentários e `.gitignore`
  em inglês.

## 2. Raiz do repositório

| Arquivo | Conteúdo |
|---|---|
| `README.md` / `.en.md` | apresentação e uso (seção 3) |
| `CHANGELOG.md` / `.en.md` | novidades por versão (seção 6) |
| `SECURITY.md` / `.en.md` | como relatar (relato privado do GitHub, nunca issue pública), versões com correção, o que entra e o que é configuração |
| `LICENSE` | a licença do repositório inteiro |
| `NOTICE` | em inglês: créditos e licenças do código de terceiros incluído, por pasta |
| `.gitattributes` | `* text=auto eol=lf` e `*.patch -text`, cada regra com o porquê em comentário |
| `.gitignore` | em blocos com título (`# ── Build output ──`, `# ── Instance data ──`), cada linha com o porquê |

**Nunca vão ao GitHub**: `.env`, `CLAUDE.md`, `.claude/`, chaves e segredos (`*.jks`,
`key.properties`), dados reais (`data/`, `backups/`), configuração local de infraestrutura.
Pastas que precisam existir num clone novo entram vazias com um marcador (`.gitkeep`).

## 3. README — ordem das seções

1. `# Nome` + linha de navegação.
2. Abertura: o que é, para quem, e em que projetos se baseia (com link).
3. `## Como funciona`
4. `## Recursos`
5. `## Rodando o servidor` (com backup e "colocando na internet").
6. `## Instalando os apps` → `## Os apps` (como compilar).
7. `## Estrutura do repositório`: bloco de código, uma linha por pasta; depois onde está a
   documentação e em que idioma.
8. `## Origem e licenças`: de onde veio cada parte, a licença dela e o que foi modificado.
9. `---` e `## Feito com auxílio de IA`: qual modelo, no quê, e que decisões, testes reais e
   revisão final são humanos.

## 4. `docs/`

| Arquivo | Para quê |
|---|---|
| `arquitetura.md` | o mapa geral |
| `roadmap.md` | fases e critério de pronto |
| `PRODUCT.md`, `DESIGN.md` | o produto e o visual |
| `PADROES_DO_PROJETO.md` | regras deste projeto |
| `padroes-base/` | o kit genérico reutilizado (inclui este arquivo) |
| `decisoes/<tema>.md` | uma decisão por arquivo |
| `historico/` | o que saiu de uso |
| `dockerhub.md` | texto da página do Docker Hub |
| `publicar-na-*.md` | passo a passo de cada loja |

Formato de `decisoes/<tema>.md`:

```markdown
# Título da decisão

**Contexto**: o problema.

**Decisão** (AAAA-MM-DD): o que foi feito, nomeando funções e arquivos.

**Por quê** / **Descartado**: as alternativas e por que ficaram de fora.

**Medido**: números reais — e o que não foi medido.
```

## 5. Versão

- **Um número para o repositório inteiro**, SemVer `X.Y.Z`. Sobe mesmo quando só uma parte
  muda; CHANGELOG e Release dizem qual parte mudou e em que versão as outras continuam.
- Todo lugar que mostra a versão muda junto (no File Browser Sync: `ARG APP_VERSION` do
  `Dockerfile`, tag da imagem no `compose.yaml`, `docker build` nos dois READMEs,
  `docs/dockerhub.md`, `version` de cada app). Android: o `+N` do build sobe a cada APK.
- Quem compara versões compara **por número**, nunca como texto (`1.0.10` > `1.0.9`).

## 6. CHANGELOG

```markdown
# Novidades

**Português** · [English](CHANGELOG.en.md)

## 1.0.9 — 2026-12

Só o app do computador (Windows e Linux).

- Frase do ponto de vista de quem usa, com os **nomes da tela em negrito**.
```

- Mais nova no topo; data só com ano e mês.
- Primeira linha diz o que mudou: "Só o app do computador (Windows e Linux).",
  "Servidor (web) e app do computador.".
- Sem jargão: o que a pessoa vê.

## 7. Commits

- **Em português**, com prefixo de tipo e, quando ajuda, a parte afetada:
  `feat(desktop): …`, `fix(web): …`, `docs: …`, `docs(readme): …`. O assunto diz o que mudou
  para quem usa; partes diferentes separadas por `;`.
- **Commits de versão separados**, depois do código:
  - só o app: `app do computador 1.0.7` e depois `CHANGELOG: 1.0.7`
  - servidor e app: `1.0.8: servidor (web) e app do computador`
  - só o servidor: `1.0.3: versão do servidor e da imagem`
- Autor = a conta do dono, **sem** `Co-Authored-By`.

## 8. Branch e tag

- Só `main`, histórico linear (`merge --ff-only`).
- Tag anotada `vX.Y.Z` (`git tag -a v1.0.9 -m "1.0.9"`); `git push <remoto> main vX.Y.Z`
  para cada remoto.

## 9. Release no GitHub

- **Título**: `<Produto> X.Y.Z`; só uma parte mudou → ` (app do computador)` no fim.
- **Corpo, nesta ordem**:

```markdown
Correção do **app do computador** (Windows e Linux). O servidor continua na 1.0.8 (`usuario/imagem:1.0.8`) e o Android na 1.0.0. Novidades: [CHANGELOG](https://github.com/<dono>/<repo>/blob/main/CHANGELOG.md).

| Arquivo | Para |
|---|---|
| `Produto-X.Y.Z-setup.exe` | Windows |
| `produto_X.Y.Z_amd64.deb` | Debian / Ubuntu |
| `Produto-X.Y.Z-x86_64.AppImage` | qualquer Linux |
| `produto-X.Y.Z.apk` | Android |

- Novidade curta, com os **nomes da tela em negrito**.

Windows: o instalador não tem assinatura digital; no aviso "O Windows protegeu o computador", clique em **Mais informações → Executar assim mesmo**.

---

*English:* o mesmo conteúdo, resumido num parágrafo.
```

- **Anexos**: todos os instaladores atuais, inclusive os que não mudaram, mais um
  `SHA256SUMS`.
- Comando: `gh release create vX.Y.Z --verify-tag --latest --title "…" --notes-file notas.md <arquivos>`.

## 10. Docker Hub

- Duas tags por versão: `X.Y.Z` e `latest`.
- Texto da página em `docs/dockerhub.md`: comentário no topo dizendo o que vai em cada campo
  (descrição curta até 100 caracteres; visão geral em Markdown); corpo em português com um
  parágrafo em inglês em itálico.

## 11. Roteiro de uma versão

1. Rodar **todos** os testes, mesmo que a mudança seja numa parte só.
2. Subir a versão (seção 5) e escrever o CHANGELOG nos dois idiomas.
3. Gerar os instaladores.
4. Commits (código, depois versão), tag, envio a todos os remotos.
5. Copiar os instaladores para onde são servidos e conferir a soma de cada um lá.
6. Criar a Release (seção 9).
7. Atualizar o servidor e conferir que subiu saudável.

## 12. Arquivos no Windows

- Fim de linha sempre LF (garantido pelo `.gitattributes`); ao clonar,
  `git config core.fileMode false`.
- `.ps1` e `.iss` em **UTF-8 com BOM** (o PowerShell 5.1 lê sem BOM como ANSI e quebra nos
  acentos).

## Fora deste padrão (configurar no site do GitHub)

Descrição e tópicos do repositório, e o **relato privado de vulnerabilidades** ligado
(Settings → Security) — o `SECURITY.md` manda as pessoas usarem ele.
