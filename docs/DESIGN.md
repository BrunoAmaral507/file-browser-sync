---
name: File Browser Sync
description: Gerenciador de arquivos e sync self-hosted, leve, sobre arquivos reais no disco.
colors:
  marca-superficie: "#3D5A73"
  marca-profunda: "#16222C"
  marca-texto: "#2E4A61"
  realce: "#2F6B5D"
  destaque: "#8C661F"
  alerta: "#B3402E"
  alerta-profundo: "#8C3323"
  fundo: "#F5F6F7"
  cartao: "#FFFFFF"
  borda: "#E2E5E9"
  texto: "#1B222A"
  mudo: "#586470"
  marca-superficie-dark: "#4A6C88"
  marca-profunda-dark: "#1D2731"
  marca-texto-dark: "#8FA9BD"
  realce-dark: "#6FA593"
  destaque-dark: "#C9A15E"
  alerta-dark: "#D98F82"
  fundo-dark: "#131A20"
  cartao-dark: "#1A2229"
  borda-dark: "#2A333C"
  texto-dark: "#E7EBEE"
  mudo-dark: "#9AA5B1"
typography:
  headline:
    fontFamily: "Roboto, sans-serif"
    fontSize: "1.7em"
    fontWeight: 700
  title:
    fontFamily: "Roboto, sans-serif"
    fontSize: "1.2em"
    fontWeight: 400
  body:
    fontFamily: "Roboto, sans-serif"
    fontSize: "1rem"
    fontWeight: 400
  label:
    fontFamily: "Roboto, sans-serif"
    fontSize: "0.8em"
    fontWeight: 500
rounded:
  sm: "4px"
  md: "8px"
  full: "50%"
spacing:
  xs: "0.25em"
  sm: "0.5em"
  md: "1em"
  lg: "1.5em"
  sidebar: "16em"
  header: "4em"
components:
  button-primary:
    backgroundColor: "{colors.marca-superficie}"
    textColor: "{colors.cartao}"
    rounded: "{rounded.sm}"
    padding: "0.5em 1em"
  button-primary-hover:
    backgroundColor: "{colors.marca-texto}"
  button-danger:
    backgroundColor: "{colors.alerta}"
    textColor: "{colors.cartao}"
    rounded: "{rounded.sm}"
    padding: "0.5em 1em"
  button-flat:
    textColor: "{colors.marca-texto}"
    rounded: "{rounded.sm}"
    padding: "0.5em 1em"
  input:
    backgroundColor: "{colors.cartao}"
    textColor: "{colors.texto}"
    rounded: "{rounded.sm}"
    padding: "0.5em 1em"
  card:
    rounded: "{rounded.md}"
  card-floating:
    backgroundColor: "{colors.cartao}"
    rounded: "{rounded.md}"
  avatar:
    backgroundColor: "{colors.marca-superficie}"
    textColor: "{colors.cartao}"
    rounded: "{rounded.full}"
    size: "2em"
---

# Design System: File Browser Sync

## Overview

**Creative North Star: "O Arquivo Bem Guardado"**

File Browser Sync parece um arquivo físico bem organizado. Tudo está no lugar, nada é decoração, e
a calma da interface é o argumento de que os arquivos estão seguros. A paleta parte de um azul
ardósia sóbrio (`marca-superficie`) sobre superfícies quase neutras, levemente frias, e reserva cor
forte para o que pede atenção: ações principais, estado de alerta e cota quase cheia.

O sistema é **plano**. A profundidade vem do contraste entre a cor de fundo e a cor de superfície,
nunca de sombra. A única exceção são os diálogos sobre overlay escurecido. Os componentes são
**sólidos e táteis**: botões cheios, com cor de marca inteira e hover visível, campos com borda
clara que muda de cor no foco, e alvos de clique generosos. A interface tem densidade de
ferramenta: listas compactas, sidebar fixa de 16em e cabeçalho de 4em.

Uma identidade para três telas: a web é a referência, e os apps Flutter (desktop e Android)
derivam da mesma fonte, `design/tokens/tokens.json`, com os mesmos dois raios e o mesmo
tratamento plano.

**Key Characteristics:**
- Azul ardósia como única voz de marca na web; vermelho só para perigo e alerta.
- Plano por padrão: superfícies separadas por tom, sem sombra em cards.
- Dois raios só (4px e 8px), mais o círculo para avatares e contadores.
- Temas claro e escuro: o escuro dessatura a paleta em vez de inverter.
- Roboto em toda a interface, com ícones Material.

## Colors

Uma paleta fria e contida, com um azul ardósia de marca e cores de estado usadas com parcimônia.
Os nomes seguem o `tokens.json`, que é a fonte de verdade. `_variables.css` e `lv_tokens.g.dart`
são gerados por `design/build-tokens.mjs` e nunca são editados à mão.

### Primary
- **marca-superficie** (claro / escuro): a cor de marca. Botão primário (`.button`), aba ativa,
  avatar, contadores, barra de cota e prompt do shell. Na web é exposta como `--blue`.
- **marca-texto**: variante para texto e hover. Hover do botão primário e texto de botão plano. Na
  web é `--dark-blue`; no escuro vira um azul claro dessaturado, legível sobre fundo escuro.
- **marca-profunda**: o tom mais escuro da marca, usado pelos apps Flutter. A web ainda não o
  consome.

### Secondary
- **realce** (verde pinho): o `secondary` do tema Flutter. Na web (`--realce`), só no estado "Em dia" do
  selo de sync (`components/sync/SyncStatusBadge.vue`).

### Tertiary
- **destaque** (ocre): o `tertiary` do tema Flutter. Na web (`--destaque`), só nos estados
  "sincronizando" e "conflito" do selo de sync.

### Neutral
- **fundo**: o fundo da página (`--background`), um pouco mais escuro que a superfície no claro.
- **cartao**: superfície de diálogos, campos, itens de lista e do card de login
  (`--surfacePrimary`).
- **Superfície baixa** (`--surfaceContainerLow`): derivada com
  `color-mix(cartao 96.5%, texto 3.5%)`. É o fundo de cards de conteúdo, da sidebar e do cabeçalho.
- **borda**: superfície secundária (`--surfaceSecondary`), usada no hover de abas e botões planos.
- **texto**: texto principal (`--textSecondary`, nome invertido herdado do upstream).
- **mudo**: texto secundário e ações (`--textPrimary` / `--action`).
- **alerta** / **alerta-profundo**: botões destrutivos, barra de cota acima de 90% e erros.

As cores funcionais do upstream ficam fora da paleta de marca e não são retintadas: ícones por tipo
de arquivo (`--icon-*`) e validação de campo (`--input-red`, `--input-green`).

### Named Rules
**A Regra da Voz Única.** Na web, `marca-superficie` é a única cor de marca. Vermelho é reservado
para perigo e alerta; nenhuma outra cor saturada entra no chrome. `realce` e `destaque` existem só
como semântica de estado de sync (selo com ícone + texto, mesmo mapeamento do app desktop), nunca
em botões, navegação ou superfícies.

**A Regra do Token Gerado.** Toda cor nova nasce em `tokens.json` ou é derivada de variáveis que
já existem com `color-mix()`. Nunca um hex solto num `.css` ou `.vue`.

## Typography

**Display Font:** Roboto (com fallback sans-serif)
**Body Font:** Roboto (com fallback sans-serif)
**Label/Mono Font:** monospace do sistema, só no shell e em textareas de código

**Character:** É uma família só, neutra e legível, que deixa o conteúdo (nomes de arquivos) em
primeiro plano. A hierarquia vem de peso e tamanho, nunca de uma segunda fonte.

### Hierarchy
- **Headline** (700, 1.7em): título da tela de login.
- **Title** (400, 1.2em): título no cabeçalho, com reticências quando não cabe.
- **Body** (400, 1rem): o texto geral. O nome de arquivo na lista vai em negrito; tamanho e data
  vão em 0.9em.
- **Label** (500, 0.8em): rótulos de formulário, abas de Configurações/Sync (700 quando ativas) e
  cabeçalhos de seção da listagem (0.9em, 500, cor `mudo`).

### Named Rules
**A Regra do Peso, Não da Fonte.** Ênfase se faz com peso (500 ou 700) e cor. Nunca se introduz
uma segunda família tipográfica.

## Layout

O app tem um shell fixo: cabeçalho de 4em no topo e sidebar de navegação de 16em à esquerda, ambos
com a superfície baixa. O conteúdo ocupa o restante sobre `fundo`. Telas de formulário usam um
`.container` com até 960px de largura. Telas de painel (Configurações, Sync) **precisam** estar
dentro de `.dashboard`, porque `.row`, `.column`, `.card` e `#nav` só recebem estilo aninhados
nela. A grade do dashboard tem duas colunas e vira uma acima de 1200px de largura de viewport.

O espaçamento é em `em`, em passos de 0.25, 0.5, 1 e 1.5. O breakpoint principal é 1024px: abaixo
dele a sidebar vira gaveta (`mobile.css`). Há breakpoints secundários em 738px (listagem) e 450px
(uploads). A listagem tem três modos: lista com colunas Nome/Tamanho/Modificado e sem separador
pasta/arquivo, mosaico e galeria. Há suporte a RTL (`html[dir="rtl"]`).

## Elevation & Depth

O sistema é plano. A profundidade vem do contraste de tom: `fundo` < superfície baixa < `cartao` no
claro, invertido de forma coerente no escuro. Cards de conteúdo, sidebar e cabeçalho não têm
sombra; o cabeçalho é separado por uma borda inferior de 1px (`--divider`). Sombra só aparece em
elementos que flutuam sobre outro conteúdo.

### Shadow Vocabulary
- **Diálogo** (`box-shadow: 0 2px 2px 0 rgba(0,0,0,.14), 0 1px 5px 0 rgba(0,0,0,.12), 0 3px 1px -2px rgba(0,0,0,.2)`):
  só `.card.floating`, o prompt modal sobre o overlay escurecido.
- **Menu flutuante** (`box-shadow: 0 2px 4px var(--borderPrimary)`): menu de contexto e dropdown
  do botão "Novo".
- **Painel lateral** (`box-shadow: 0 0 5px var(--borderPrimary)`): painel de detalhes, busca e
  gaveta mobile.

### Named Rules
**A Regra do Plano por Padrão.** Superfícies em repouso são planas. A sombra existe só para o que
flutua sobre outro conteúdo (diálogo, menu, painel). Um card de conteúdo com sombra é um erro.

## Shapes

São dois raios, iguais aos do app desktop (`app_theme.dart`: `radiusSmall = 4`,
`radiusLarge = 8`). Cantos discretos (4px) ficam em controles: botões, campos e `code` inline.
Cantos suaves (8px) ficam em contêineres: cards, diálogos, menu de contexto e itens do mosaico.
Avatares, contadores e botões de ação só com ícone são circulares. As bordas são finas (1px),
semitransparentes e derivadas do texto.

## Components

### Buttons
Sólidos e táteis: cor inteira, sem gradiente, sem sombra.
- **Shape:** cantos discretos (4px).
- **Primary:** fundo `marca-superficie`, texto branco, padding 0.5em 1em. É o botão "Novo" da
  listagem e o "Salvar" dos formulários.
- **Hover / Focus:** o fundo escurece para `marca-texto`, com transição de 0.1s. Desabilitado fica
  em opacidade 0.5 e `cursor: not-allowed`.
- **Danger (`.button--red`):** fundo `alerta`, para ações destrutivas em prompts.
- **Regra:** a ação principal de cada tela ("Novo", "Nova pasta sincronizada", "Salvar", "Começar
  a sincronizar") é sempre o botão cheio. "Parear dispositivo" é **secundário** de propósito: o app
  desktop pareia sozinho ao entrar com a conta, e o código manual é exceção. O plano fica para ações
  secundárias.
- **Flat (`.button--flat`):** transparente, texto `marca-texto` em frase normal (nunca CAIXA ALTA), hover em `borda`.
  Usado em ações secundárias de diálogos (Cancelar).

### Cards / Containers
- **Tokens por tema:** `--cardBackground` e `--cardBorder` (gerados em `design/build-tokens.mjs`).
  No claro, card branco com borda fina (a superfície baixa de 3,5% sumia contra o fundo #F5F6F7); no
  escuro, superfície baixa por tom, sem borda.
- **Corner Style:** cantos suaves (8px).
- **Background:** superfície baixa para conteúdo; `cartao` para `.card.floating`, que se destaca
  contra o que está atrás.
- **Shadow Strategy:** nenhuma em conteúdo; sombra de diálogo só no flutuante (ver Elevation &
  Depth).
- **Internal Padding:** título com 1.5em 1em 1em.

### Inputs / Fields
- **Style:** fundo `cartao`, borda de 1px `--borderPrimary`, cantos de 4px, padding 0.5em 1em.
- **Focus:** a borda vira `marca-superficie` com 1.5px, sem glow. O hover reforça a borda
  (`--borderSecondary`).
- **Error / Valid:** fundo `--input-red` / `--input-green`. Campos de senha usam `PasswordInput.vue`
  com botão de mostrar/ocultar dentro do campo.

### Navigation
- **Estrutura da sidebar:** Arquivos · Sincronização · **Minha conta** (todos: Perfil e Links
  compartilhados) · **Administração** (só admin: Usuários, Sincronização, Geral) · Sair. As opções
  pessoais nunca dividem tela com as da instância. No Perfil, só o essencial fica visível (idioma,
  senha); os ajustes técnicos herdados do upstream ficam em "Avançado" recolhido. As rotas antigas
  `/settings/{global,sync-engine,users}` redirecionam para `/admin/*`.
- **Sidebar:** itens de 1.1em, sem pill nem fundo no item ativo. O ativo tem texto em
  `marca-texto` (`--dark-blue`), peso 600, e borda esquerda de 3px em `marca-superficie`. O rodapé tem a barra de cota, que fica em `alerta` acima de 90% de uso.
- **Abas (Configurações / Sync):** labels de 0.8em em `mudo`. O ativo tem texto em `marca-texto`,
  700, com underline de 2px em `marca-superficie` e **sem wash de fundo**. Hover em `borda`.
- **Foco por teclado:** `:focus-visible` desenha um contorno de 2px em `marca-texto` com 2px de
  afastamento, em qualquer controle. O reset global `outline: 0` continua valendo para mouse.
- **Cabeçalho:** 4em de altura, ações só com ícone e avatar circular do usuário à direita.

### Selo de estado de sync
É o componente que carrega a promessa de confiança do produto
(`components/sync/SyncStatusBadge.vue`). Ícone Material + texto curto, sempre os dois, em 0.85rem/500,
com o mesmo mapeamento do app desktop:
- **Em dia** (`check_circle`, `realce`).
- **Sincronizando / Verificando alterações / Aguardando…** (`sync`, `destaque`; o ícone gira só nos
  estados ativos e para com `prefers-reduced-motion`).
- **N conflitos** (`warning`, `destaque`).
- **Disco ausente** (`usb_off`, `--dark-red`): o `.stfolder` sumiu. Vem antes de "Pausada", porque a
  rotina de verificação pausa a pasta nesse caso e o motivo importa mais que o efeito.
- **Erro** (`error`, `--dark-red`, nunca `--red`, que fica abaixo de 4.5:1 no escuro).
- **Pausada / Estado indisponível / Verificando estado…** (`pause_circle` / `help_outline` /
  `autorenew`, cor `mudo`).

O estado é buscado na abertura da tela e atualizado por eventos ao vivo. Um estado desconhecido nunca
aparece como "em dia", e nunca se mostra o nome cru do Syncthing. O selo **não** é região viva; quem
anuncia mudanças é o resumo da página (abaixo), com um único `role="status"`.

### Resumo de sincronização
`components/sync/SyncSummary.vue`, no topo da lista de pastas, responde "meus arquivos estão seguros?"
numa linha: o pior estado entre as pastas vira o título (Disco ausente > Erro > Conflitos >
Sincronizando > Tudo em dia), com ícone de 2em no tom do selo. **"Tudo em dia" significa servidor e
aparelhos:** o verde só aparece se as pastas estão em dia **e** algum dispositivo pareado conectou
nas últimas 24 h (`DEVICE_STALE_MS` em `utils/syncStatus.ts`). Caso contrário, o título fica em tom
de atenção ("Em dia no servidor, mas nenhum aparelho conectou nas últimas 24 h"), e o detalhe nomeia
o aparelho ("debian-bruno sem conectar há 1 mês"). Um dispositivo ausente há mais de 24 h também
aparece em atenção nas listas. A linha de detalhe traz o número de
pastas, as pausadas e a presença dos dispositivos ("1 de 2 online" / "dispositivo visto há X"). Cada
pasta mostra ainda "verificada há X · última alteração há Y". Cada dispositivo mostra "Online agora" /
"Visto há X" / "Ainda não conectou", com ícone + texto.

O mapeamento fica em `utils/syncStatus.ts` e tem duas formas. O **selo completo** (ícone + texto)
aparece nas telas de Sync e na seção "Sincronização" do painel de detalhes. A **marca compacta** é o
mesmo ícone, sobre um disco da cor da superfície, no canto inferior direito do ícone de pasta na
listagem. Ela só aparece em pastas que são elas mesmas sincronizadas, e o rótulo entra no
`aria-label` da linha. Na listagem, o estado vem de um snapshot (`stores/syncStatus.ts`, TTL de 15s)
atualizado a cada navegação.

### Navegação de uma pasta sincronizada
A pasta abre na **Visão geral** (`views/sync/SyncFolderOverview.vue`): onde estão os arquivos, com
"Abrir em Arquivos", atividade, contadores que levam às abas e aparelhos com a pasta. O nome da
pasta na lista é link para ela, e em Arquivos o ⋮ de uma pasta já sincronizada oferece "Ver
sincronização". As abas de Conflitos e Erros mostram a contagem quando há itens.
Abaixo do caminho, o cabeçalho da pasta mostra o selo de estado, o modo e "Pausar/Retomar". As abas
seguem a mesma ordem do ⋮ da lista (`SYNC_FOLDER_PAGES`): Conflitos, Erros, Versões, Configurações
(problemas primeiro).

As subpáginas de uma pasta (Versões, Conflitos, Erros, Configurações) abrem com
`components/sync/SyncFolderNav.vue`. Acima vai o caminho "Sincronização › nome da pasta" (link em
`marca-texto`), que substitui a seta de voltar, e abaixo as abas no mesmo estilo de
Configurações/Sync. O card de cada subpágina tem só o nome da seção. Nunca use a tag `<nav>` em
componentes de página, porque `base.css` estiliza todo `<nav>` como a sidebar fixa. Use
`role="navigation"`.

### Página de pastas sincronizadas
Acima de 1200px, a lista de pastas (até 60em) fica ao lado de um painel de dispositivos de 22em
(nome + presença + "Gerenciar"). Abaixo disso o painel desce para baixo da lista.

### Estados vazios e de falha
Uma lista vazia se explica com `components/EmptyState.vue`: ícone, título, uma frase do que vai
aparecer ali e por que estar vazio está tudo bem, e opcionalmente a ação principal. Uma lista ou um
formulário que **falhou** ao carregar usa `components/LoadFailed.vue` ("Não foi possível carregar"
+ "Tentar de novo"). Falha nunca aparece como estado vazio ("Nenhum erro"), e um formulário de
edição só é renderizado depois que os dados reais chegam, para nunca salvar valores padrão por cima
dos reais. Em `<script setup>`, não dê a uma ref o nome camelCase de um componente usado no template
(`loadFailed` sombreia `<load-failed>`).

### Menu de contexto
Fundo `cartao`, borda de 1px, cantos de 8px e sombra de menu, com 180 a 260px de largura. É o mesmo
componente para clique direito, o botão "..." da linha, o dropdown "Novo" e o "⋮" de cada pasta
sincronizada. Ao abrir, mede o próprio tamanho e se reposiciona dentro da janela (abre para a esquerda ou para cima
quando falta espaço), transparente (`opacity`, nunca `visibility`, que bloqueia o foco durante a
transição dos itens) até estar posicionado. Abaixo de 736px vira um sheet fixo na base da tela, com
itens de 48px. Tem semântica de menu (`role="menu"`/`menuitem`): o foco entra no primeiro item ao
abrir, as setas, Home e End navegam, Esc fecha e devolve o foco a quem abriu, e Tab fecha. Itens destrutivos usam `.action--danger` (texto e ícone em `--dark-red`). Dentro de um
`.card` o menu é teleportado para o `body`, porque o card corta o overflow.

### Linhas de lista com ações
Cada linha mostra estado e informação primeiro e **no máximo uma** ação visível, a contextual,
quando há algo a resolver ("Resolver conflitos", "Ver erros"). O resto fica no "⋮". Abaixo de 736px a
ação contextual desce para baixo da informação e o "⋮" fica no canto superior direito.

### Tela de login
É o único lugar com gradiente: diagonal de `marca-superficie` até ela mesma misturada com 45% de
preto, com um card elevado no centro e um selo circular com gradiente. Repete a composição do login
do app desktop. É uma **exceção deliberada** à regra do plano por padrão: o card flutua sobre um fundo
colorido, o mesmo papel de um diálogo.

## Do's and Don'ts

### Do:
- **Do** gerar cores a partir de `design/tokens/tokens.json` com `node design/build-tokens.mjs`, e
  derivar variações com `color-mix()` sobre variáveis existentes.
- **Do** reaproveitar o vocabulário do upstream (`--blue`, `--surfacePrimary`, `.button`, `.card`,
  `ContextMenu`) antes de criar qualquer classe ou variável nova.
- **Do** envolver toda tela de painel em `.dashboard`.
- **Do** usar o sistema de prompts (`layoutStore.showHover`, `.card.floating`, `ConfirmAction.vue`)
  para qualquer confirmação.
- **Do** validar cada mudança visual nos dois temas.
- **Do** manter estados de hover e foco claramente visíveis em todo controle.

### Don't:
- **Don't** pôr sombra em cards de conteúdo, na sidebar ou no cabeçalho.
- **Don't** usar `--blue` como cor de texto: no escuro ele é um token de superfície (~2.7:1). Texto
  de marca usa `--dark-blue`.
- **Don't** usar raios fora de 4px, 8px e círculo.
- **Don't** pintar fundo ou pill atrás de aba ou item de navegação ativo; a seleção é cor, peso e
  underline.
- **Don't** usar `window.confirm`, `alert` ou `prompt`.
- **Don't** escrever hex solto em `.css` ou `.vue`, nem editar `_variables.css` ou
  `lv_tokens.g.dart` à mão.
- **Don't** retintar as cores funcionais de tipo de arquivo (`--icon-*`) nem de validação
  (`--input-*`).
- **Don't** mostrar termos do Syncthing, Device IDs ou o nome interno "Levia" na interface.
