# Identidade Visual — Sistema de Design Base

> Companheiro de [`BASE-DE-PROJETO.md`](BASE-DE-PROJETO.md). Este arquivo separado existe
> porque **a marca muda a cada projeto novo; as regras de design, não**.
>
> **A paleta abaixo é um exemplo de referência**, não a marca de projeto nenhum específico.
> Troque os valores de cor pela marca real do projeto (logo, brief, paleta do cliente) e
> mantenha as **regras** — contraste, papel de cada token, comportamento do modo escuro,
> densidade, nomenclatura de componente. É a estrutura que se reaproveita, não o hexadecimal.

## 1. Princípios (o que não muda, seja qual for a cor da marca)

1. **Cor de superfície ≠ cor de texto, mesmo quando nascem da mesma marca.** Um tom pensado
   para pintar o fundo de um botão quase nunca tem contraste suficiente para ser texto sobre
   fundo claro, e vice-versa. Tratar os dois como o mesmo token é o erro mais comum de tema
   escuro: clarear a cor de superfície para funcionar como texto deixa o *fundo* do botão
   ilegível. São dois tokens desde o primeiro dia: `--marca-superficie` e `--marca-texto`.
2. **Modo escuro não é o claro invertido, e não é neon.** A marca continua reconhecível — o
   tom principal não muda de família —, mas satura menos e cobre menos área. Cor de marca
   saturada cobrindo a tela inteira em fundo escuro cansa em poucas horas de uso; cor de
   marca em pontos (item ativo, número em destaque, botão) é o que se sustenta num
   aplicativo que alguém olha o dia inteiro.
3. **No escuro, menu e área de trabalho trocam de profundidade relativa.** No claro, o menu
   costuma ser o bloco mais escuro e a área de trabalho o "papel". No escuro isso se
   inverte: a área de trabalho vira o tom mais profundo da tela, e o menu sobe um degrau —
   passa a ser só mais uma superfície, não um bloco de cor pintando o canto.
4. **Cor sinaliza estado; não decora.** Vermelho/amarelo/verde existem para status
   (erro, atenção, sucesso) e nada mais. Se a paleta tem uma cor "para cada coisa", ela para
   de significar qualquer coisa.
5. **Densidade da aplicação inteira mora numa variável só.** A maioria dos frameworks de UI
   mede espaçamento e fonte em unidade relativa à raiz (`rem`/`em`). Ajustar o tamanho base
   da raiz redimensiona a interface inteira de forma coerente — a alternativa (espalhar
   classe de espaçamento menor por quarenta telas) deixa sempre alguma tela fora do padrão.
6. **Marcação de estado por traço, não por banho de cor.** Pintar a linha inteira de uma
   tabela só funciona quando o estado marcado é exceção. Numa lista filtrada por "atrasado",
   por exemplo, quase toda linha se qualifica — o banho de cor vira o fundo da tabela e
   deixa de significar nada. Uma barra fina na borda (3px) continua visível de relance e
   aguenta a tabela inteira marcada sem comer a legibilidade do texto.

## 2. Definindo a paleta do projeto

### 2.1 Se já existe marca (logo, guia de estilo, paleta do cliente)

Extraia os tons principais do material existente e mapeie cada um para o papel certo da
tabela de tokens (§2.3) — para o papel que a **regra** pede, não para a posição que "parece"
certa a olho. Um tom de logo pensado para pintar superfície raramente serve como texto
(princípio 1); calibre `--marca-texto` separadamente, mesmo que nasça da mesma família de
cor do logo, e teste-o em contraste antes de aprovar (§9).

### 2.2 Se não existe marca nem ideia de por onde começar

Não é para adivinhar um hex sozinho, e não é para simplesmente herdar o placeholder de §2.3
como decisão definitiva — ele é só exemplo de estrutura. O percurso:

1. **Responder 2-3 perguntas rápidas** (além do que já foi dito no Passo 3 de
   `INICIO-DE-PROJETO.md`, pergunta 1 — produto/público):
   - **Personalidade desejada**: sério/institucional, vibrante/moderno, neutro/técnico, ou
     outra descrição livre — vale responder em palavras, não em cor.
   - **Setor/domínio**: setores regulados (saúde, financeiro, jurídico) puxam para paletas
     mais contidas; produto de consumo tolera mais saturação.
   - **Alguma cor a evitar**: conflito com concorrente direto, ou restrição já conhecida do
     time.
2. **Receber 2-3 paletas completas e nomeadas**, não uma cor solta — cada uma já com todos os
   tokens de §2.3 preenchidos, contraste calculado para claro e escuro (§3), e uma frase de
   personalidade. Por exemplo: "Azul-petróleo + grafite — sóbria, para produto B2B sério" vs.
   "Verde-esmeralda + terracota — mais quente, para atendimento direto ao consumidor". A
   escolha é **entre opções prontas e já calibradas**, não a partir de um campo de hex em
   branco.
3. **Depois de escolhida**, a paleta eleita substitui os valores de §2.3 (na cópia deste
   arquivo específica do projeto) — a estrutura de papéis e as regras de §1/§3 não mudam, só
   os tons.

Isso vale tanto rodando `INICIO-DE-PROJETO.md` pela primeira vez quanto em qualquer momento
posterior em que a resposta à pergunta 5 daquele roteiro for "não sei, me ajuda a escolher".

### 2.3 Paleta de exemplo (placeholder — trocar pelos tons da marca do projeto)

Família **índigo + coral** — escolhida aqui só como ilustração de uma paleta com papéis bem
separados; troque os hex, mantenha os papéis.

| Token | Papel | Exemplo (claro) |
|---|---|---|
| `--marca-superficie` | Fundo de botão primário, item de menu ativo, faixa de destaque. Sempre com texto claro por cima. | `#3B4B7A` (índigo) |
| `--marca-profunda` | Fundo do menu lateral / barra de navegação; tom mais escuro da família. | `#141B2E` |
| `--marca-texto` | Cor de texto quando a marca aparece como link, título de seção ou número em destaque — **token independente**, calibrado para contraste sobre o fundo de conteúdo, não derivado da superfície. | `#3B4B7A` no claro, dessaturado no escuro (ver §3) |
| `--realce` | Acento secundário: números grandes de indicador, ícone de destaque. | `#C4472F` (coral queimado — versão escurecida do coral vivo, para valer como texto) |
| `--destaque` | Terceira cor da marca, usada com parcimônia (badge de promoção, aviso não-crítico). | `#E8A33D` (âmbar) |
| `--fundo` | Fundo da área de trabalho. | `#F4F5F8` |
| `--texto` | Texto padrão. | `#12141C` |
| `--cartao` | Fundo de cartão/painel. | `#FFFFFF` |
| `--borda` | Linha divisória, borda de cartão e de célula. | `#E3E5EC` |
| `--mudo` | Texto secundário: legenda, rótulo de indicador, texto apagado. | `#68707E` |
| `--alerta` | Vermelho de erro/estado crítico. | `#C0392B` |
| `--hover` | Fundo sutil ao passar o mouse/tocar. | `rgba(18,20,28,.04)` |
| `--sombra` | Sombra de cartão, discretíssima. | `0 1px 2px rgba(18,20,28,.05)` |

**Regra de calibração, não de gosto:** `--realce` precisa passar em contraste **como texto**
sobre `--fundo` e sobre `--cartao` (mínimo AA, 4.5:1 para texto normal). Se a cor "de marca"
mais vibrante falhar nesse teste — o que é comum, cores de marca costumam ser escolhidas para
logotipo, não para parágrafo —, ela vira cor de traço/ícone/decoração, e uma variante mais
escura da mesma família assume o papel de texto. Descobrir isso depois de pintar quarenta
telas com a cor errada é o defeito mais caro de se corrigir nesta lista.

## 3. Modo escuro (regras de conversão, não uma segunda paleta arbitrária)

| Token | Exemplo (escuro) | Por quê |
|---|---|---|
| `--marca-texto` | `#8C97C4` (índigo dessaturado) | Índigo saturado sobre fundo escuro passa de 9:1 de contraste e "vibra" — a tela inteira parece pulsar. Um tom dessaturado mantém ~7:1, lê igual, não cansa. |
| `--fundo` | `#12161F` (quase neutro, viés frio) | Grafite frio, não a cor da marca cobrindo a janela — isso pareceria tema de mídia, não ferramenta de trabalho. |
| `--cartao` | `#1A2029` | Um degrau acima do fundo. |
| `--marca-profunda` (menu) | `#1D2434` | Sobe um degrau em vez de ficar mais escuro que o fundo — no claro o menu era o bloco escuro; no escuro ele é só mais uma superfície. |
| `--borda` | `#2C3444` | |
| `--mudo` | `#8D96A8` | |
| `--alerta` | `#C97C7C` | Vermelho puro de tema claro passa de 8:1 no escuro e domina a tela; a versão dessaturada mantém o sinal sem gritar. |
| `--hover` | `rgba(255,255,255,.04)` | |
| `--sombra` | `none` | Sombra em fundo escuro geralmente não lê como profundidade — some ou vira mancha; borda faz o trabalho de separar cartão de fundo. |

**Amarrar as variáveis do próprio framework de UI ao token do projeto**, e não só criar
CSS por cima. Bibliotecas como Bootstrap ou Material pintam tabela, input, select e modal
com as próprias variáveis internas — se o tema escuro só troca `background` de fora, esses
componentes continuam com o cinza padrão da biblioteca, que aparece como um remendo sobre um
cartão da cor certa. Redefinir as variáveis internas do framework resolve todos os
componentes de uma vez, em vez de perseguir um por um.

**Badges e sinalizações de status ficam mais quietos no escuro**, não do mesmo jeito
"aceso": um verde de sucesso a 9:1 de contraste no claro vira, no escuro, um verde-limão que
puxa o olho antes do conteúdo em si. Mirar contraste ~6:1 com fundo translúcido em vez de
cor sólida mantém a leitura sem competir com o resto da tela.

## 4. Tipografia e densidade

- Pilha de fonte do sistema (`system-ui`) ou uma fonte de interface neutra — não é o lugar
  para personalidade tipográfica forte; a marca aparece na cor e no ícone, não na fonte de
  parágrafo.
- Tamanho base da raiz é a única alavanca de densidade (princípio 5). Ajustar para baixo em
  aplicações densas (tabela como tela principal) e verificar que **legendas em versalete não
  encolhem junto** — elas têm um piso de legibilidade próprio; abaixo dele, a legenda para de
  economizar espaço e passa a apagar informação.
- Título de seção: versalete pequeno, peso 600, letter-spacing levemente aberto, cor
  `--marca-texto` ou `--mudo`, com fio divisório embaixo — funciona como rótulo, não como
  título editorial.

## 5. Componentes-base e nomenclatura

Prefixo curto de 2-3 letras do projeto (ex.: `xx-`) para não colidir com classes utilitárias
do framework de UI de base:

| Classe (exemplo) | Papel |
|---|---|
| `.xx-cartao` | Contêiner de conteúdo: fundo `--cartao`, borda `--borda`, raio de canto médio, sombra `--sombra`. |
| `.xx-stat` | Número em destaque de indicador — grande, peso alto, cor `--marca-profunda`/`--marca-texto`. |
| `.xx-stat-legenda` | Rótulo do número acima — pequeno, versalete, `--mudo`. |
| `.xx-realce` | Texto que usa `--realce` — nunca a cor de superfície bruta. |
| `.btn-marca` / `.btn-marca-contorno` | Botão primário e sua variante contorno, expressos como variáveis do próprio sistema de botão do framework de UI (não `background` cravado — isso quebra estado ativo/hover/desabilitado do componente). |
| `.badge-<status>` | Uma classe por valor de enum de status (ex.: `ativo`, `cancelado`, `suspenso`, `pendente`) — cor e fundo próprios, claro e escuro. **O nome do status vem do domínio do projeto**; o padrão é ter uma classe por valor, não uma cor genérica reaproveitada. |
| `.xx-titulo-secao` | Ver §4. |

## 6. Tabela como componente (não o padrão cru do framework de UI)

Numa aplicação de gestão a tabela costuma ser a tela inteira na maioria das rotas — vale
tratá-la como componente de primeira classe:

1. **Fundo transparente na célula**; quem dá o fundo é o cartão em volta. Sem isso, o
   framework de UI pinta cada célula com o próprio tom de fundo e a tabela vira um
   retângulo de cor ligeiramente errada dentro do cartão.
2. **Cabeçalho como legenda**: versalete pequeno, cor `--mudo`, fio embaixo — ele não disputa
   atenção com os dados.
3. **Um fio entre linhas, nenhum na última.** Evitar zebra em tabela larga (muitas colunas):
   a listra vira textura visual e cansa mais do que ajuda.
4. **Hover marcando a linha inteira.** Em tabela larga a pessoa perde a linha ao rolar
   horizontalmente ou ao ler para a direita; o hover é o que resolve isso.
5. **Estado de linha (atrasado, crítico, em risco) marcado por barra na borda esquerda**
   (princípio 6), nunca pintando a linha inteira.
6. **Padding vertical de célula enxuto.** O padrão de muitos frameworks de UI reserva
   espaço vertical generoso pensando em formulário, não em grade densa de dados — numa tela
   de quarenta linhas isso é várias linhas de altura gastas em ar.

## 7. Navegação lateral (sidebar) — padrão de comportamento

- **Bloco de marca fixo no topo, rodapé (usuário/sair) fixo embaixo; só a lista de itens
  rola.** Barra que rola inteira leva a logo embora da vista.
- **Modo trilho (colapsado, só ícone)**, preferência lembrada localmente (ex.:
  `localStorage`), aplicada **antes** da página desenhar — decidir isso depois do
  carregamento faz a barra nascer larga e encolher na frente de quem está olhando.
- **Um grupo de menu aberto por vez** (acordeão), ancorado no grupo da rota atual — evita
  que o menu cresça mais que a tela em sistemas com muitos destinos (30+ é comum em
  ferramenta de gestão).
- **Busca de tela dentro do próprio menu**, filtrando o que já está desenhado e renderizado
  por permissão do servidor — a busca nunca revela destino que o usuário não pode abrir,
  porque ela só filtra o que o servidor já decidiu mostrar.
- **Abaixo do breakpoint de tablet, a barra vira gaveta** (fora do fluxo, `position: fixed`,
  entra por transformação), com véu de fundo que fecha ao toque fora e uma faixa fixa no
  topo mostrando marca + título da rota atual — é a única informação de "onde estou" quando
  o menu não está visível.
- **Altura da gaveta/barra usa a unidade de viewport dinâmica do CSS** (`100dvh`), não a
  estática (`100vh`), com a estática como reserva para navegador antigo — em celular, a
  unidade estática conta a tela com a barra de endereço recolhida, então fica mais alta que
  o espaço realmente visível e o rodapé do menu acaba escondido atrás do teclado do sistema.

## 8. Responsividade — mesma Definition of Done da arquitetura

Ver seção 10 de `BASE-DE-PROJETO.md`. Resumo aplicado a componentes visuais:

- Nenhuma tela com rolagem horizontal a 390 px.
- Verificar a 360 / 390 / 768 px.
- Alvo de toque de 44 px em botão e link de ação.
- Tabela larga: cartão empilhado, contêiner com rolagem própria, ou coluna secundária
  escondida — nunca a página inteira rolando de lado.
- Campo de formulário com fonte **igual ou maior que 16px** em telas de toque — abaixo
  disso, o Safari de iOS aplica zoom automático ao focar o campo, e a página fica deslocada
  até o usuário afastar os dedos manualmente.

## 9. Acessibilidade

- Contraste mínimo AA (4.5:1 texto normal, 3:1 texto grande/ícone) — testar especificamente
  o token `--realce`/`--marca-texto` sobre `--fundo` e sobre `--cartao`, nos dois temas.
- Nunca comunicar estado só por cor — acompanhar com ícone, texto ou padrão (a barra lateral
  de estado da §1.6, por exemplo, é reforço visual, não substituto do texto do status).
- Foco visível em todo elemento interativo, inclusive dentro de componentes customizados de
  menu/dropdown.
- Rótulo (`label`) associado a todo campo de formulário; atributo de acessibilidade em ícone
  usado como botão sem texto.

## 10. Aplicando em outras stacks

O sistema acima é uma **lista de tokens com papéis definidos** — implementável em qualquer
mecanismo de estilo:

- **CSS puro / variáveis nativas**: exatamente como nas tabelas acima, em `:root` e
  `[data-tema="escuro"]` (ou equivalente por `prefers-color-scheme`).
- **Tailwind**: os tokens viram `theme.extend.colors` no `tailwind.config`, com um par
  claro/escuro por token e a estratégia `darkMode: 'class'` para permitir escolha manual do
  usuário além do sistema.
- **CSS-in-JS / styled-components / design tokens de React**: os tokens viram um objeto de
  tema único, consumido por `ThemeProvider`; os componentes (`Card`, `Stat`, `Badge`) mapeiam
  1:1 para a lista da seção 5.
- **Backend (Nest/API)**: não estiliza nada, mas pode ser a fonte única do enum de status
  (`ativo|cancelado|suspenso|...`) que o front usa para escolher a classe de badge — evita
  que front e back divirjam sobre quais status existem.

## 11. Checklist antes de entregar uma tela

- [ ] Usa os componentes/tokens existentes — não inventa cor ou espaçamento novo se já existe
      utilitário equivalente.
- [ ] Testada nos dois temas (claro/escuro).
- [ ] Testada nas três larguras (360/390/768).
- [ ] Estados vazio, carregando e erro previstos — nenhuma lista "quebrada" quando não há
      dado.
- [ ] Nenhum status comunicado só por cor.
- [ ] Botão/link de ação com alvo de toque de 44 px.
- [ ] Tabela larga com plano declarado de responsividade.
