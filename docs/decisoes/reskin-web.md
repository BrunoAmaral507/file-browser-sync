# Decisão: como reestilizar o frontend web

## Retintar as variáveis CSS existentes, não introduzir um vocabulário novo

**Contexto**: o filebrowser já usa CSS custom properties para cor, definidas em
`frontend/src/css/_variables.css` e consumidas em todo o app (`--background`, `--surfacePrimary`,
`--textPrimary`, `--action`, `--blue`, etc.), com alternância de tema via
`document.documentElement.className = "light" | "dark"` (`frontend/src/utils/theme.ts`) — não via
atributo `data-*` nem só `prefers-color-scheme`.

O `docs/padroes-base/IDENTIDADE-VISUAL-BASE.md` (kit genérico) sugere um vocabulário de tokens
semânticos próprio (`--marca-superficie`, `--realce`, `--fundo`, etc.). Isso foi inicialmente
implementado como um arquivo `tokens.css` separado — mas nada no app o consumia, e adotá-lo de
verdade exigiria caçar e reescrever toda referência de cor em todos os arquivos CSS e componentes
Vue existentes.

**Decisão**: `design/build-tokens.mjs` gera `design/tokens/tokens.json` (a paleta,
como especificação/fonte de verdade) e usa esses valores pra **regenerar
`frontend/src/css/_variables.css` diretamente, com os MESMOS nomes de variável que o app já usa**
— só os valores mudam. Variáveis de identidade (`--blue`, `--dark-blue`, `--red`/`--dark-red`,
`--background`, `--surfacePrimary`, `--surfaceSecondary`, `--action`, `--textPrimary`,
`--textSecondary`, `--moon-grey`) são retintadas pra paleta do produto. Cores funcionais
(`--icon-*`, `--input-*`, divisores/overlays com alpha) ficam **inalteradas** — são sinalização de
tipo de arquivo/estado de formulário, não identidade de marca, e mudar não tem benefício de design,
só risco.

**Por quê**: já que todo componente já consome corretamente essas variáveis (inclusive nos dois
temas), retintar reaproveita 100% da cobertura existente com uma mudança de um arquivo só —
garantia de que nenhum canto do app fica com a cor antiga por esquecimento. Reescrever para um
vocabulário novo exigiria tocar dezenas de arquivos CSS e componentes sem ganho real de design.

**O que foi descartado**: manter `tokens.css` com o vocabulário semântico do kit genérico como
arquivo à parte, importado além de `_variables.css`. Descartado porque criaria duas fontes de cor
convivendo (a antiga, ainda referenciada por todo o app, e a nova, não referenciada por nada),
sem migração real — pior que não ter token novo nenhum.

**Modo escuro**: `_variables.css` já seguia a regra de "dessaturar, não inverter" do
`IDENTIDADE-VISUAL-BASE.md` para a maioria das variáveis (dark reusa a mesma paleta funcional,
retinta só fundo/superfície/texto). A única extensão feita aqui foi adicionar um override de
`--blue`/`--dark-blue` no bloco `:root.dark` (o upstream não tinha overrides pra essas duas — reusava
o azul vívido do modo claro em ambos os temas). Isso segue a mesma regra: o azul da marca, no
escuro, usa uma variante mais clara/dessaturada (`marcaSuperficieDark`/`marcaTextoDark`) em vez do
azul saturado do claro.

## Continuação: botão "New" no topo da listagem de arquivos (referência Nextcloud)

**Contexto**: com a paleta e a entrada de sincronização na sidebar já feitas (ver seção acima e
"Fase 1 — status" do roadmap), o usuário pediu pra continuar o reskin web usando uma instância
local do Nextcloud (`nextcloud-reference`, Docker, porta 8081) como referência visual. Comparando
lado a lado: os ícones coloridos por tipo de arquivo (`css/listing-icons.css`, pasta azul, PDF
vermelho, planilha verde, apresentação laranja etc.) e a visualização em lista com colunas
Nome/Tamanho/Modificado já batiam com o padrão do Nextcloud sem nenhuma mudança — só faltava a
diferença estrutural real: o Nextcloud tem um botão azul de destaque "+ Novo" no topo do conteúdo
(dropdown com pasta/arquivo/upload), enquanto o filebrowser só tinha "New folder"/"New file" como
itens soltos na sidebar (ao lado da navegação, sem destaque visual, e visíveis mesmo fora da tela
de arquivos).

**Decisão**: adicionar `components/files/NewButton.vue` — um botão `.button` (a classe já é o azul
sólido do produto, mesma usada em `buttons.new` nas telas de Users/Rules/Share, então zero CSS
novo pro botão em si) que abre um dropdown com "New folder"/"New file"/"Upload", reaproveitando
100% de componentes e prompts já existentes (`ContextMenu.vue` + `Action.vue` + os prompts
`newDir`/`newFile`/`upload` que já existiam). Renderizado em `FileListing.vue` acima da listagem
(`#listing-toolbar`, novo, só `display:flex` + padding). Removidos os botões "New folder"/"New
file" da sidebar (`Sidebar.vue`) — a sidebar agora é só navegação, mesma divisão de
responsabilidade que o Nextcloud usa (menu lateral = navegar entre seções; ação de criar = botão
de destaque no conteúdo).

**Por quê**: de novo, zero vocabulário novo — o botão usa a cor de marca já retintada
automaticamente (não precisou nenhum ajuste de cor), e o dropdown reaproveita o mesmo par
`ContextMenu`/`Action` que a listagem já usa pro menu de clique direito, só ancorado embaixo do
botão em vez da posição do cursor. Ficou mais simples que inventar um componente de dropdown do
zero, e automaticamente herda qualquer ajuste futuro de estilo desses componentes compartilhados.

**Validado**: `pnpm typecheck`/`lint`/`build` limpos; end-to-end no browser real contra o Docker —
pasta criada/apagada de verdade via o novo botão, upload abre o prompt de escolha arquivo/pasta,
clique fora fecha o dropdown, sem erros no console.

## Continuação: lista contínua (sem separador "Folders"/"Files") no modo list

O Nextcloud mostra pastas e arquivos como uma lista única e contínua (pastas primeiro, sem
cabeçalho de seção entre elas). O filebrowser sempre teve um `<h2>"Folders"</h2>`/`<h2>"Files"</h2>`
separando os dois grupos, em todos os modos de visualização. Removido só no modo `list`
(`isListView`, novo computed em `FileListing.vue`) — os modos `mosaic`/`mosaic gallery` (grades de
ícones grandes) mantêm o cabeçalho, já que ali a separação ainda ajuda a escanear uma grade densa
de ícones sem nome de coluna nenhum. Mudança de template pura (um `v-if` a mais em cada `<h2>`),
sem CSS novo — validado no browser real com pasta+arquivo misturados na mesma listagem.

## Continuação: menu "..." por linha (item antes deixado de lado por escopo/risco)

**Contexto**: no Nextcloud, cada linha tem um botão "..." que reabre o mesmo menu de ações do
clique direito. O filebrowser só tinha esse menu via clique direito ou via a barra de ferramentas
que aparece no topo quando algo está selecionado — nenhum atalho por linha. Isso tinha sido
propositalmente deixado de fora de uma etapa anterior por mexer em `ListingItem.vue`, que já tem
lógica própria e não-trivial de clique/duplo-clique simulado, toque longo (seleção múltipla no
celular) e arrastar-e-soltar.

**Decisão**: em vez de duplicar a lógica de permissões/seleção do menu de contexto num componente
novo, o botão "..." só **dispara o mesmo fluxo do clique direito**: seleciona o item (se ainda não
estiver selecionado) e despacha um evento `contextmenu` sintético no próprio elemento `.item`, que
borbulha pro mesmo `ContextMenu.vue` compartilhado que `FileListing.vue` já usa — zero estado novo,
zero duplicação de que ações aparecem pra qual permissão. Só renderizado no modo `list`, com
`@click.stop`/`@mousedown.stop`/`@touchstart.stop` pra não vazar cliques pra linha por baixo dele.

**Problema real encontrado e corrigido**: `css/listing-icons.css` estiliza **qualquer** `<i>`
descendente de `.item` pra desenhar o ícone de pasta/tipo de arquivo (`[data-dir="true"] i`,
`[data-ext=...] i::before`) — não só o ícone principal da linha. O ícone novo do botão "..." também
é um `<i>` descendente, então herdava o `content: "folder"` do `::before`, aparecendo colado na
frente do "more_vert" (um ícone de pasta azul + os três pontinhos, em vez de só os três pontinhos).
Corrigido com um reset de maior especificidade
(`#listing .item .row-menu i::before { content: none }` + `color: inherit`) — usa o seletor `#listing`
(ID) especificamente pra garantir que vence as regras baseadas em classe/atributo do
`listing-icons.css`, não importa a ordem de carregamento dos dois arquivos CSS.

**Achado de processo durante a validação (não era um bug de verdade)**: ao testar, pareceu que o
clique direito tinha PARADO de funcionar — o menu de contexto sempre aparecia com
`top:0;left:0;display:none` mesmo depois de clicar. Investigando, havia **dois** elementos
`.context-menu` na página ao mesmo tempo (um do `NewButton.vue`, adicionado na etapa anterior, e o
real da listagem) e o script de teste sempre pegava o primeiro via `document.querySelector`, que é
o errado. O recurso nunca quebrou — foi um erro de metodologia de teste, não uma regressão. Fica
registrado aqui porque é o tipo de armadilha que se repete: telas com mais de um componente do
mesmo tipo montado simultaneamente precisam de um seletor que desambigue (classe extra, ou indexar
explicitamente), não só o seletor genérico do componente.

**Validado**: `pnpm typecheck`/`lint`/`build` limpos, `go build ./...` limpo; end-to-end no browser
real — botão seleciona o item certo e abre o menu com todas as ações (Share/Rename/Copy/Move/
Delete/Download/Info), apaga de verdade; clique simples (seleção) e duplo-clique (navegação)
seguem funcionando sem regressão.

## Continuação: painel de detalhes lateral (pedido explícito, escopado ao que existe de verdade)

**Contexto**: eu tinha mapeado o painel de detalhes do Nextcloud (abas Compartilhando/Atividades/
Versões, tudo num painel lateral) como "feature nova, não reskin", e o usuário pediu explicitamente
pra construir mesmo assim ("crie o painel de detalhes"). Antes de implementar, um levantamento
factual (grep completo do backend/frontend, não suposição) confirmou:
- **Compartilhamento**: real, já pronto (`share/`, `http/share.go`, `api/share.ts`) — só link
  público (sem "compartilhar com usuário X"), múltiplos links por arquivo, dados retornados
  (`hash`/`expire`/`hasPassword`), tudo já consumido por `Share.vue`.
- **Versões de arquivo comum**: não existe. Só pastas registradas como `SyncFolder` (domínio
  `sync/`) têm histórico via Syncthing (`.stversions/`) — um arquivo fora de uma pasta sincronizada
  não tem nenhum histórico acessível.
- **Atividades/log de auditoria**: não existe em lugar nenhum do código, backend ou frontend.
- **Painel lateral deslizante**: não existia nenhum padrão desse tipo no frontend — o único
  mecanismo de overlay era o sistema de "prompts" (`layoutStore`), sempre renderizado como modal
  centralizado (`.card.floating`), nunca como painel lateral.

**Decisão**: construir só o que é real — duas abas, "File information" (portado do antigo modal
`Info.vue`, mesmo conteúdo) e "Share" (lista/cria/apaga link, reaproveitando a API que `Share.vue`
já usa). **Sem fingir Atividades/Versões** — uma aba vazia ou com dado fake seria pior que não ter
a aba; se o usuário quiser essas duas depois, são projetos de feature à parte (versionamento de
arquivo comum exigiria decidir um mecanismo do zero, já que não é coberto pelo Syncthing fora de
uma `SyncFolder`; atividades exigiria um log de auditoria novo no backend).

**Decisão técnica**: o painel usa um estado próprio no `layoutStore`
(`showDetailsPanel`/`openDetailsPanel`/`closeDetailsPanel`), fora da pilha de prompts modais — ele
precisa persistir e refletir a seleção atual enquanto o usuário navega entre pastas (mesmo padrão
do painel do Nextcloud), o que não combina com o sistema de prompts (empilha e fecha um de cada
vez). O ícone de preview reaproveita a estrutura de aninhamento exata que `listing-icons.css` já
exige (`.file-icons` ancestral > elemento com `data-dir`/`data-type`/`data-ext` > `<i>` descendente)
pra herdar cor e glyph do ícone sem escrever nenhum CSS de cor novo — mesmo princípio de "retintar,
não reinventar" das outras decisões deste documento.

**Validado**: `pnpm typecheck`/`lint`/`build` limpos, `go build ./...` limpo (nenhuma mudança de
backend — só consumo de endpoints já existentes); end-to-end no browser real: painel abre com
metadados corretos, checksum real revelado sob demanda (MD5 de arquivo vazio conferido:
`d41d8cd98f00b204e9800998ecf8427e`), link de compartilhamento criado/listado/apagado de verdade,
fecha corretamente, sem erros no console.

## Continuação: cor da barra de cota (achado real ao revisar a sidebar)

O usuário pediu pra olhar a barra de cota de armazenamento na sidebar (rodapé, "188 GiB of 206 GiB
used"). `components/ProgressBar.vue` (componente de terceiro genérico, adaptado pro Vue 3) tem
`bar-color`/`bg-color` com default hardcoded (`#2196f3` azul vívido do Material Design, `#eee`
cinza claro) — nunca foi retintado porque `Sidebar.vue` não passava essas props, então a barra
sempre usou a cor genérica do componente em vez da paleta do produto, mesmo depois do retinte de
`_variables.css`. Corrigido passando `bar-color="var(--blue)"`/`bg-color="var(--divider)"`
(acompanha tema claro/escuro automaticamente) e um novo computed `quotaBarColor` que troca pra
`var(--red)` quando o uso passa de 90% (testado de verdade: a instância Docker local está em ~91%
de uso, então a barra já aparece vermelha na prática). Validado no browser real, sem erros de
console.

## Continuação: tela de login (primeira tela nunca comparada com o Nextcloud)

Comparando com o login do Nextcloud: o dele tem um card visivelmente destacado (fundo distinto do
resto da página, sombra) e alternância de mostrar/ocultar senha (ícone de olho). O do filebrowser
tinha o formulário flutuando direto sobre `var(--surfacePrimary)` — o MESMO valor que o card usaria
se tivesse um, então nenhuma sombra/borda criava contraste algum — e nenhuma forma de ver a senha
digitada.

**Decisão**: `#login` passa a usar `var(--background)` (fundo de página, mais escuro/claro que a
superfície de card conforme o tema) e o `<form>` ganha o mesmo estilo de sombra já usado em `.card`
(`dashboard.css`) — reaproveita a distinção background/surface que o resto do app já tem, não
inventa uma cor nova. Pro mostrar/ocultar senha, não havia nenhum padrão equivalente em outro
lugar do app pra reaproveitar (verificado via grep) — construído do zero, mas simples: um botão
posicionado dentro do campo que alterna `type="password"`/`"text"`, ícones Material já disponíveis
(`visibility`/`visibility_off`). Aplicado nos dois campos de senha (login e confirmação no modo de
cadastro).

**Validado**: `pnpm typecheck`/`lint`/`build` limpos; end-to-end no browser real — card visível com
sombra, toggle alterna o tipo do campo mantendo o valor digitado, login de verdade continua
funcionando (POST real, redirect pra `/files/`).

## Continuação: PasswordInput.vue extraído e aplicado em todo campo de senha

O botão de mostrar/ocultar senha da tela de login virou um componente reutilizável
(`components/PasswordInput.vue`, com `<style scoped>` — não precisou tocar CSS global nenhum) e foi
aplicado em todo outro campo `type="password"` do app onde fazia sentido: `Profile.vue` (Change
Password, os 3 campos), `UserForm.vue` (criar/editar usuário), `CurrentPassword.vue` (prompt de
reautenticação), e os dois fluxos de criar link de compartilhamento (`prompts/Share.vue`, o modal
original, e a aba "Share" do `DetailsPanel.vue` novo).

**Deixado de fora deliberadamente**: o campo de senha da página pública de compartilhamento
(`views/Share.vue`) usa a diretiva customizada `v-focus` pra autofoco — uma diretiva numa tag de
componente aplica no elemento raiz do componente (o `<div class="password-field">` wrapper), não
num elemento interno específico, então convertê-lo quebraria o autofoco daquela página. Não valia
o risco pra um campo que já funcionava bem.

`v-model.trim` nos dois campos de senha de compartilhamento virou `.trim()` explícito no ponto de
uso (`submit`/`createShare`) — o modificador `.trim` do `v-model` nativo não se repassa
automaticamente pra um componente customizado do jeito que se aplicava a um `<input>` puro.

**Achado durante a validação, não um bug do Vue**: o primeiro rebuild mostrou o campo "Password" de
`UserForm.vue` faltando por completo na tela de criar usuário — editei o template usando
`<password-input>` sem adicionar o `import` correspondente no script. Um componente sem import
resolve pra um elemento HTML desconhecido — nem TypeScript nem o build de produção acusam isso (só
o aviso de desenvolvimento do Vue, que a build de produção não emite) — então passou batido até o
teste real no browser mostrar o campo ausente. Corrigido, e conferido que todo outro arquivo editado
tinha o import certo antes de dar por encerrado. Fica registrado porque é o tipo de erro silencioso
que só aparece testando de verdade, nunca no `typecheck`/`lint`.

**Validado**: end-to-end no browser real em cada um dos 6 pontos — login, Change Password (com a
classe de validação verde/vermelha ainda funcionando), criar usuário, e os dois fluxos de criar
link de compartilhamento (toggle alterna o campo, valor preservado, submissão real cria o link com
senha, hash retornado pelo backend).

## Continuação: página pública de compartilhamento (7º ponto do PasswordInput)

O campo de senha de `views/Share.vue` (a página que um destinatário externo vê ao abrir um link
protegido) tinha ficado de fora da conversão anterior por usar a diretiva `v-focus` pro autofoco —
uma diretiva numa tag de componente aplica no elemento raiz do componente (o wrapper), não num
elemento interno específico, o que quebraria o autofoco se convertido sem mais nada.

**Decisão**: `PasswordInput.vue` ganha uma prop `autofocus` que chama `.focus()` no `<input>` real
via `ref` dentro de `onMounted` — mesmo efeito do `v-focus`, só que aplicado internamente ao
elemento certo. Com isso o 7º ponto também usa o componente, sem exceção.

**Comparação com o Nextcloud**: a página pública em si (ícone colorido por tipo, nome, tamanho,
modificado, botões Download/Abrir, QR code) já batia razoavelmente bem com o padrão do Nextcloud
sem precisar de mais ajuste — a diferença real era só a falta do toggle de senha, agora corrigida.

**Validado**: end-to-end no browser real — arquivo compartilhado com senha, página pública
acessada como um visitante veria, toggle funciona preservando o valor, submissão real da senha
abre o arquivo.

## Continuação: aviso de upstream arquivado, reescrito pro contexto do fork

O card admin-only em `views/Settings.vue` mostrava o aviso genérico do File Browser original
("File Browser is being archived...") sem nenhum contexto de que esta instância é um fork mantido
à parte — texto que faz sentido no projeto original, mas é confuso aqui (o usuário perguntou o que
fazer com ele; decisão: reescrever, não esconder nem deixar como estava).

**Decisão**: reescrito pra deixar claro que o produto é **construído sobre** o File Browser (que
foi arquivado), e que a responsabilidade por patches de segurança no código-base passa a ser de
quem mantém esta instância a partir da data de arquivamento — mantém o aviso real (é informação
legítima), só com o contexto certo. O link pro status/problemas de segurança conhecidos do projeto
original continua apontando pro mesmo lugar real. Usa a constante `name`
(`window.FileBrowser.Name`, configurável por quem sobe a instância) via interpolação `{name}` na
mensagem, em vez de hardcodar "File Browser" — assim que o produto for renomeado de verdade (hoje
ainda no placeholder), o aviso passa a dizer "`<Nome real>` é construído sobre o File Browser"
sozinho, sem precisar editar esse texto de novo. Enquanto o nome não for trocado, o texto fica com
uma repetição meio estranha ("File Browser é construído sobre o File Browser") — esperado, resolve
sozinho quando o produto for renomeado.

**Achado durante a validação**: as chaves `sunsetTitle`/`sunsetBody`/`sunsetLink` nunca tinham sido
traduzidas pro `pt-br.json` (só existiam em `en.json`) — o banner sempre apareceu em inglês pra
usuários em português, mesmo com o resto da UI traduzido. Corrigido junto, com tradução real nos
dois idiomas.

**Validado**: no browser real nos dois idiomas (troca de idioma de verdade via Settings, não
simulação) — texto renderiza corretamente em cada um, link continua funcionando, sem erros no
console.

## Bug real: botão "New" só abria/fechava a cada dois cliques

Reportado pelo usuário depois de todas as validações acima ("o botão new não funciona") — passou
despercebido em toda a validação anterior porque os testes usavam `.click()` via JavaScript
(dispara o evento diretamente, sem o timing de um clique de mouse real) em vez de cliques reais do
usuário.

**Causa raiz**: `ContextMenu.vue` fecha em qualquer clique no `document`, registrando esse listener
via um `watch()` — que roda um tick DEPOIS de `open` virar `true` (timing assíncrono do Vue). O
botão do `NewButton.vue` que abre/fecha o menu não tinha `.stop` no seu próprio `@click`, então
esse mesmo clique também borbulhava até o `document`. A cada clique alternado, esse clique borbulha
enquanto o listener do CICLO ANTERIOR ainda não tinha sido removido (a remoção também é
assíncrona), disparando um `close()` redundante que dessincroniza o estado interno (`open`) do que
realmente devia acontecer. Resultado: clique 1 abre, clique 2 fecha (parece certo, por
coincidência), clique 3 deveria reabrir mas o estado já tinha sido revertido por engano — não fazia
nada visível. Se repete a cada dois cliques.

**Correção**: `@click.stop="toggle"` no botão — esse clique nunca precisa chegar ao `document`, já
que o próprio botão já trata abrir E fechar diretamente; só cliques em outro lugar da página devem
passar pelo listener de "fechar ao clicar fora". Conferido que nenhum outro uso de
`ContextMenu.vue` no app (o clique-direito da listagem, o menu "..." por linha) tem esse padrão de
"fechar ao clicar de novo no mesmo gatilho" — só o `NewButton.vue` tinha esse risco.

**Lição sobre metodologia de teste**: `.click()` via JavaScript não reproduz esse bug porque não
segue o mesmo timing de um clique de mouse real sob automação de browser — reforça que testes de
UI que dependem de timing de eventos (listeners de documento, watchers assíncronos) precisam ser
validados com cliques reais (`computer.left_click`), não só chamadas diretas ao DOM.

**Validado**: cliques reais consecutivos no browser (não simulados) — 6 cliques seguidos alternando
abrir/fechar corretamente em todos, clique fora fecha, fluxo completo de criar pasta funciona.

## Retint do chrome pro visual do app desktop (raios/sombras/superfícies)

**Contexto**: depois do reskin completo do app desktop Flutter (estilo ownCloud Desktop, ver
`docs/roadmap.md` Fase 6), o usuário pediu o mesmo tratamento visual na web. O desktop usa uma
linguagem visual simples e bem definida: só 2 raios (`radiusLarge=8px`/`radiusSmall=4px`,
`app_theme.dart`), cards **sem sombra** (diferenciação por cor de superfície — `surfaceContainerLow`
— em vez de elevação Material) e navegação sem "pill"/wash atrás do item selecionado (só underline
fino + peso de fonte).

**Decisão de escopo**: manter a sidebar lateral da web como está estruturalmente — o desktop usa
barra superior horizontal, mas convertê-la seria uma mudança de navegação, não só de estilo, e o
usuário optou por não arriscar isso. Escopo = chrome principal (sidebar/header/cards/botões/
listagem) + abas de Configurações + telas de Sync (que já reusam `.dashboard`/`.card`/`.button`
genéricos, então herdam o retint sem precisar editar nenhum `.vue`).

**`--surfaceContainerLow`, a única variável nova necessária**: mapeando os papéis que o desktop
deriva (`onSurfaceVariant`/`outlineVariant`/`surfaceContainerLow`) contra o que a web já tinha,
só faltava um — `--divider` já cobre `outlineVariant`, `--textPrimary` já cobre `onSurfaceVariant`.
Adicionada em `design/build-tokens.mjs` (**não direto em `_variables.css`, que é gerado** — rodar
`node design/build-tokens.mjs` depois de editar o gerador), derivada só de variáveis já existentes:
```css
--surfaceContainerLow: color-mix(in srgb, var(--surfacePrimary) 96.5%, var(--textSecondary) 3.5%);
```
Replica `Color.lerp(surface, onSurface, 0.035)` do Flutter — mesmo precedente do gradiente do
`login.css` (`color-mix()` a partir de variáveis existentes, nunca um hex novo solto).

**Cards sem sombra, exceto `.card.floating`**: `.card` (conteúdo — Settings, Sync, Share, listagem
mosaico) trocou a elevação Material de 3 camadas por `background: var(--surfaceContainerLow)`.
`.card.floating` (prompts/modais, via `Prompts.vue`) **manteve** a sombra — ele aparece sobre um
overlay escurecido, papel equivalente a um `Dialog` do Flutter, que o próprio `app_theme.dart` trata
diferente de `Card` (só `cardTheme` zera `elevation`, `dialogTheme` não mexe nisso). A sombra
removida do `.card` base foi só realocada pra `.card.floating`, com fundo `--surfacePrimary` (mais
claro que `--surfaceContainerLow`, pra "estourar" contra o card por trás).

**Abas de Configurações/Sync perdem o wash de fundo**: `.dashboard #nav ul li.active::before`
pintava um retângulo de `var(--blue)` a 8% de opacidade atrás do item ativo — removido, mantendo só
a cor + `border-bottom` (underline) já existentes, com `font-weight: 700` adicionado. Bate com o
`_NavTab` do desktop (seleção só por cor + peso + underline fino de 2px, nunca bloco de fundo —
decisão documentada no próprio `app_shell.dart` como resposta a feedback direto do usuário durante
o reskin do desktop).

**Validado**: `pnpm run build` (typecheck + vite build) e `pnpm run lint` limpos; rebuild do binário
Go + imagem Docker; verificação visual real no browser nos dois temas (troca de verdade via
Settings > Global > Theme, não simulação) — sidebar/header com fundo sutilmente distinto do
conteúdo, abas sem wash, cards sem sombra e cantos maiores, prompts ainda se destacando sobre o
overlay escurecido, listagem em modo mosaico com hover funcionando, sem erros no console. Ambiente
revertido pro tema "System default" (estado original) ao final.
