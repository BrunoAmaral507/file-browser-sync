# Base de Projeto — Padrão de Plataforma Modular Multiempresa

> **Para agentes:** se este é o **início** de um projeto novo (ainda sem stack, domínio ou
> identidade visual decididos), leia primeiro [`INICIO-DE-PROJETO.md`](INICIO-DE-PROJETO.md)
> — ele traz o roteiro de perguntas a fazer antes de qualquer código. Se o projeto já está
> em andamento e a dúvida é de convenção, leia este arquivo por inteiro: ele é o índice —
> antes de criar pasta, tabela/coleção, rota ou permissão, confira se já existe convenção
> aqui. Se a convenção precisar mudar, muda-se **este arquivo primeiro**, o código depois.
>
> Identidade visual (cores, tipografia, componentes, responsividade) está em
> [`IDENTIDADE-VISUAL-BASE.md`](IDENTIDADE-VISUAL-BASE.md) — arquivo separado de propósito,
> porque a marca muda a cada projeto novo e a arquitetura não.
>
> Para auditar código e consistência de um projeto **já em andamento** contra este padrão
> (bugs, segurança, aderência às regras abaixo, padrões visuais), use
> [`REVISAO-DE-PROJETO.md`](REVISAO-DE-PROJETO.md) — é o terceiro arquivo do mesmo kit,
> usado depois que o projeto já tem código escrito.

## 0. Origem e propósito deste documento

Este é um **padrão extraído de um projeto real** (uma plataforma modular multiempresa em
produção) e **generalizado** para servir de ponto de partida a qualquer projeto novo,
**independente da stack**. Não é uma cópia de um sistema específico: são as decisões
estruturais que se provaram — na prática, com dado real, sob carga de trabalho — e que
valem para qualquer aplicação que precise crescer em módulos, atender mais de um cliente
(tenant) na mesma base, e continuar legível depois de um ano de entregas.

Use isto como o **esqueleto**. O produto, o domínio de negócio e a marca são de cada
projeto; a forma como as peças se encaixam é o que este documento fixa.

## 1. O que esta base resolve

Três decisões de fundo sustentam tudo o resto, e valem tanto para um monólito Laravel
quanto para um backend Nest com frontend React separado:

- **Multi-tenant (multiempresa)**: o mesmo sistema atende vários clientes/organizações sem
  que um enxergue o outro. Isolamento não é uma tela — é uma invariante do banco e da
  camada de dados.
- **Base única, escopo por coluna**: um banco, uma conexão, um backup. O isolamento vem de
  uma coluna de identificação do tenant (`tenant_id`/`empresa_id`/`organization_id`) e de um
  escopo automático — nunca de bases físicas separadas por cliente (isso escala mal e
  multiplica o custo de operar).
- **Módulos como pastas fechadas**: cada assunto (financeiro, vendas, RH, catálogo...) é uma
  unidade que se instala e se desliga sem quebrar as outras. Um **núcleo** central resolve só
  seis perguntas — quem entra, em qual tenant está, o que pode fazer, quais módulos existem,
  como se chega neles, e o que foi feito — e **não conhece regra de negócio nenhuma**.

Esses três pontos são independentes de linguagem. O que muda por stack é só o mecanismo
(seção 14).

## 2. Três formas de módulo (e como escolher entre elas)

Nem todo "módulo" é igual. Definir isso errado cedo custa caro depois — vira dependência
circular ou cadastro duplicado. Três formas, e um critério de decisão para cada uma:

| Forma | Quando usar | Regra |
|---|---|---|
| **Domínio central** | Entidades que se referenciam mutuamente e não existem sozinhas (num ERP: Cliente ↔ Contrato ↔ Fatura; num SaaS de projetos: Projeto ↔ Tarefa ↔ Usuário). | Vivem juntas num núcleo de domínio. Espalhar por módulos criaria ciclo de dependência — e arquitetura que precisa de ciclo para funcionar está descrevendo o domínio errado. |
| **Módulo autossuficiente** | Assunto novo que não depende do domínio central para existir (ex.: Folha de pagamento, Integração bancária, Central de ajuda). | Cria as próprias tabelas/coleções com prefixo próprio, os próprios modelos, e **não importa** classe de outro módulo. Se precisar falar com outro, é por evento ou serviço publicado. |
| **Módulo que referencia o centro por id** | Assunto próprio e completo, mas que toca o domínio central em pontos contáveis (ex.: módulo de mapa/rede que aponta para "qual contrato passa por esta porta"). | Tem tabelas próprias, mas guarda **ponteiros** (`contrato_id`, `projeto_id`) para o centro. Guardar o id é livre; importar a classe do centro só se o **assunto do módulo for aquela entidade** — nunca por conveniência de tela. |

**A regra que nunca se quebra, em qualquer uma das três formas: nenhum módulo importa
classe de outro módulo.** A convergência é sempre pelo centro (ou por evento/rota nomeada),
nunca de lado. Isso é o que permite instalar/desinstalar um módulo sem quebrar os outros.

**Cadastro que dois módulos usam sobe para o domínio central** — mas só quando os dois
critérios batem ao mesmo tempo: (a) o dado responde "que coisa é isto" e não "o que este
módulo faz com ela", **e** (b) é consumido por dois módulos ou mais **hoje**, não "um dia
talvez". Enquanto for um módulo só, a tabela fica nele.

**Integração opcional entre módulos** é sempre por *rota nomeada* (ou endpoint descoberto em
runtime) com checagem de existência antes de oferecer o botão/ação — nunca por import. Com o
módulo de destino desinstalado, o botão some em vez da tela quebrar. Para o caso oposto — um
módulo precisar **vetar** algo no outro — o padrão é um registro central de exclusões que o
módulo vetado consulta sem conhecer quem vetou.

## 3. Multi-tenancy: o isolamento é automático, nunca manual

Regra de ouro: **o dia em que alguém esquecer o filtro de tenant numa consulta, o escopo já
filtrou por ela.** Ninguém escreve `WHERE tenant_id = ...` à mão em código de negócio.

Mecanismo, generalizado:

1. Todo registro de negócio carrega a coluna do tenant.
2. Um **escopo automático** (global scope no ORM, middleware de query, política de linha no
   banco) filtra toda leitura pelo tenant do contexto atual.
3. A **escrita recusa** se não houver tenant no contexto — nunca grava "sem dono" por engano.
4. Fora do ciclo de requisição (job assíncrono, tarefa agendada, script), o contexto é
   **explícito e obrigatório** — nunca "o que já estava lá". Processo assíncrono não tem
   sessão nem middleware; se a classe-base de trabalho assíncrono não fixar isso, mais cedo
   ou tarde um job roda sem tenant e grava ou lê a base inteira sem avisar ninguém.
5. Consulta que **precisa** atravessar tenants (relatório consolidado, painel de operação
   interna) é uma exceção explícita no código, com justificativa escrita — nunca o padrão.

**PK própria + referência de origem.** Quando o sistema recebe dado de uma origem externa
(migração de outro sistema, sincronismo periódico, importação), a tabela guarda:

| Coluna | Papel |
|---|---|
| id próprio (auto-incremento/UUID) | a chave real do seu banco |
| `tenant_id` | de quem é o registro — o que o escopo filtra |
| `origem_sistema` | de onde veio (nome do sistema de origem), nulo se nasceu aqui |
| `origem_id` | o id que o registro tinha lá |

Índice único em `(tenant_id, origem_sistema, origem_id)`. Motivo: o registro nº 1 existe em
todo tenant, e o id de origem só é único **dentro** de uma origem — usar o id externo como PK
funciona com um cliente e quebra no segundo. Toda carga/sincronismo faz `upsert` sobre esse
trio, nunca `insert` cru: idempotência vem do banco, não de um `if` no script de importação.
**Nunca casar registros por coincidência de id** (`id == origem_id`) mesmo que funcione hoje —
é dívida que vence no dia em que existir um segundo tenant ou uma segunda origem.

Por stack: Laravel → trait de model + global scope; Node/Nest com Prisma ou TypeORM →
middleware de query / interceptor que injeta o filtro, ou row-level security no Postgres;
qualquer SPA (React etc.) → o tenant nunca é decidido no cliente, só o servidor resolve e
aplica o escopo — o front no máximo exibe o tenant ativo.

## 4. Controle de acesso: ação é a unidade real, nível é o atalho

Duas camadas, sempre:

- **Ação** é o que o código de fato verifica: `financeiro.fatura.baixar`,
  `folha.remessa.aprovar`. Cada módulo declara as suas num manifesto (seção 6).
- **Nível** é o atalho de administração, quatro degraus por módulo:

| Nível | O que libera |
|---|---|
| Sem acesso | Módulo some do menu; endpoint responde proibido |
| Só consultar | Abre e lê; nenhuma ação que grava |
| Trabalhar | O dia a dia: lançar, importar, conferir, gerar |
| Administrar | O estrutural: cadastro, parâmetro, configuração |

Por que as duas camadas e não uma só: nível sozinho não separa "quem gera" de "quem aprova"
— segregação de função que qualquer auditoria financeira ou de compliance cobra. Ação
sozinha, por outro lado, vira uma tela de trezentas caixinhas que ninguém administra na
prática. O nível concede as ações marcadas com peso igual ou menor; quem precisa de precisão
liga ou desliga ação por ação, e o perfil passa a aparecer como "Personalizado".

**Perfis são por tenant.** O mesmo usuário pode ser Administrador num tenant e Consulta
noutro — nativo, sem gambiarra por cima do modelo de permissão.

**Travas inegociáveis, sempre com teste automatizado cobrindo cada uma:**

1. O perfil Administrador de um tenant não pode ser editado nem excluído a ponto de
   desaparecer.
2. Nenhuma gravação pode deixar um tenant sem ao menos um administrador ativo.
3. Ninguém altera o próprio nível de acesso.
4. Usuário só enxerga e troca para o tenant em que tem perfil.
5. Toda mudança de permissão, perfil, usuário ou tenant vai para auditoria com autor,
   horário, tenant, valor anterior e valor novo.

Por stack: Laravel → `spatie/laravel-permission` com o recurso *teams*; Node/Nest → CASL,
ou RBAC próprio com claim de tenant no token e checagem central (guard/interceptor), nunca
espalhada em cada controller; front (React etc.) → esconder botão é cortesia de UX, a
decisão de verdade é sempre do servidor.

## 5. Manifesto de módulo (independente de framework)

Todo módulo publica um manifesto — `module.json`, `module.config.ts`, o que a stack usar —
com o mesmo formato conceitual:

```json
{
  "chave": "vendas",
  "titulo": "Vendas",
  "descricao": "Funil comercial e propostas.",
  "icone": "cart",
  "grupo": "Comercial",
  "ordem": 30,
  "escopo": "tenant",
  "menu": [
    { "rotulo": "Propostas", "rota": "vendas.propostas.index", "nivel": "ver" }
  ],
  "acoes": [
    { "chave": "proposta.criar", "rotulo": "Criar proposta", "nivel": "operar" },
    { "chave": "proposta.aprovar", "rotulo": "Aprovar proposta", "nivel": "administrar" }
  ]
}
```

`escopo`: `tenant` (padrão — os dados do módulo pertencem a um tenant) ou `global` (módulo do
sistema como um todo, raro). Todo módulo publica automaticamente as três ações de nível
(`<chave>.ver`, `<chave>.operar`, `<chave>.administrar`) além das que declarar. Um comando/rotina
de sincronização (`sincronizar-acessos` ou equivalente) lê todos os manifestos, publica as
permissões e remove as órfãs — roda a cada deploy, nunca é passo manual esquecível.

## 6. Onde cada coisa mora (mapa genérico)

```
projeto/
├── core/                        ← o núcleo. Zero regra de negócio.
│   ├── acesso/                     níveis, ações, guard/gate, middleware, travas
│   ├── tenants/                    tenant, contexto, escopo, troca de tenant
│   ├── modulos/                    manifesto, registro e descoberta
│   ├── auditoria/                  trilha e consulta
│   └── http|api/                   telas/endpoints de Administração
├── dominio/                     ← o DOMÍNIO CENTRAL (entidades inseparáveis — seção 2)
├── modulos/
│   └── <nome>/
│       ├── module.json             manifesto: chave, menu, ações, escopo
│       ├── http|api/                controllers/rotas/endpoints
│       ├── validacao/               toda escrita passa por aqui (DTO/FormRequest/schema)
│       ├── modelos/                 entidades das tabelas que o módulo cria
│       ├── politicas/               autorização por recurso
│       ├── servicos/                regra de negócio que não cabe na entidade
│       ├── migrations/
│       ├── views|componentes/       referenciadas com namespace do módulo
│       ├── rotas/
│       └── testes/
├── docs/                        ← arquitetura, decisões, estudos de domínio
└── testes/
    ├── nucleo/                      travas e isolamento entre tenants
    └── qa/                          smoke test das telas/endpoints
```

Nomenclatura: núcleo e domínio central sem prefixo de tabela; módulo novo com o prefixo do
módulo (`vendas_propostas`, `folha_remessas`). Views/componentes de módulo são referenciados
com o namespace do módulo (`vendas::propostas.index`, ou `@vendas/propostas` num monorepo),
nunca por caminho relativo direto — é o que permite ligar/desligar o módulo sem quebrar
referência.

## 7. Documentação viva (o que evita reexplicar o projeto a cada sessão)

Um arquivo por camada de frequência de leitura — a lição por trás disso é que **documento
que ninguém consegue ler inteiro é documento que não está sendo lido**:

| Arquivo | Papel | Quando abrir |
|---|---|---|
| `CLAUDE.md` / `AGENTS.md` (raiz) | O que se aplica a **toda** tarefa: o que é o projeto, stack, convenções que quebram em silêncio, regras de trabalho, segurança. Curto de propósito — se passar de ~250 linhas, quebrar em `docs/`. | Toda sessão |
| `docs/arquitetura.md` | Toda decisão estrutural: onde cada coisa mora, os três tipos de módulo, o modelo de multi-tenant. | Antes de criar pasta, tabela, rota ou permissão |
| `docs/decisoes.md` (índice) + `docs/decisoes/<tema>.md` | Uma entrada por decisão estrutural: o quê, quando, por quê, o que foi descartado. Serve para não reabrir a mesma discussão em seis meses. Quebrado por tema quando o arquivo único passa de ~10 KB. | Quando a dúvida for "por que a estrutura é assim" |
| `modulos/<nome>/LEIA-ME.md` | O que o módulo faz, tabelas próprias, ações de permissão, e **a armadilha específica dele** (o que já quebrou uma vez). | Antes de mexer no módulo |
| `docs/roadmap.md` | O que já existe e o que falta. | Planejamento |

Cada decisão registrada segue o mesmo formato: **contexto → decisão → por quê → o que foi
descartado (e por quê) → o que ficou de fora**. O "descartado" importa tanto quanto o
"decidido": é o que impede alguém de propor de novo, seis meses depois, a alternativa que já
foi avaliada e rejeitada.

## 8. Fluxo de entrega e qualidade

- **Versionar sempre.** Commit por entrega; nunca trabalho pela metade indo para o histórico
  principal.
- **Uma frente de trabalho por tarefa/conversa.** Isolamento físico (worktree, branch,
  container) — não é regra de conduta, é estrutural: no momento de decidir o que entra no
  commit, a informação de "quem escreveu o quê" já não existe se duas frentes escrevem no
  mesmo diretório ao mesmo tempo.
- **Porta de qualidade única, antes de cada commit**: lint/formatter + verificação de tipos
  (ou análise estática) + suíte de testes. O comando dessa porta deve ser **um só** e rápido
  o bastante para rodar em todo laço (segundos, não minutos) — se ficar lento, separar em
  "porta de commit" (rápida, todo dia) e "porta de release" (mais cara: migração completa
  contra o banco real, teste de atualização entre versões, etc.), nunca misturar as duas.
- **Paralelismo de teste ajustado à máquina, não a um número fixo.** Máquina com pouca
  memória e processo demais falha com erro de sistema operacional que **se disfarça de teste
  quebrado** — a causa real (memória) fica escondida atrás de um sintoma que não fala dela.
  Preferir um script que meça recurso livre e decida, a um número cravado em configuração.
- **Commit automático só quando a porta de qualidade está verde.** Nunca automático: porta
  vermelha, trabalho pela metade, segredo/credencial no diff, escrita em ambiente de
  produção.
- **Publicar em produção é sempre gatilho humano explícito**, mesmo com commit automático
  liberado — são decisões de risco diferente.

## 9. Segurança (não negociável, em qualquer stack)

- **Isolamento entre tenants é a invariante nº 1.** Toda consulta de negócio passa pelo
  escopo; teste de vazamento entre tenants faz parte da suíte, sempre.
- **Escrita sem validação declarada não entra.** Nunca aceitar o corpo da requisição inteiro
  sem schema/DTO/FormRequest. Mass assignment fechado — lista explícita do que pode ser
  preenchido por fora.
- **Autorização é do servidor, nunca do cliente.** Esconder um botão na interface é
  cortesia; a decisão de permitir mora no middleware/guard/policy.
- **Login com limite de tentativas em duas camadas**: por conta (com escada de tempo que
  cresce a cada bloqueio seguido) e por rede/IP (contra quem testa uma senha em muitas
  contas — o freio por conta sozinho não pega isso, porque cada conta conta suas falhas
  separadamente). Toda tentativa falha vira registro auditável, mesmo a que não bloqueia
  nada — sem isso um ataque inteiro não deixa rastro.
- **A tela nunca confirma que uma conta existe.** Mesma mensagem para senha errada, usuário
  inexistente e usuário inativo; o motivo real vai só para a trilha de auditoria interna.
- **Sessão**: cookie `HttpOnly`, `SameSite`, `Secure` sob HTTPS, id regenerado no login,
  invalidado no logout e ao trocar a senha (a suspeita mais comum por trás de troca de senha
  é conta comprometida — deixar a sessão antiga de pé anula o gesto).
- **Segredo nenhum em arquivo versionado.** Credencial só em variável de ambiente ou cofre;
  nunca commitada, nunca em log.
- **Cabeçalhos de resposta padrão**: proteção contra sniffing de tipo, contra clickjacking,
  política de referrer e de permissões.

## 10. Responsividade — Definition of Done

Toda tela/entrega só está pronta quando passa neste critério, verificado antes da entrega,
não depois de uma reclamação:

1. **Nenhuma tela entrega com rolagem horizontal na largura de um celular comum (390 px).**
   Critério objetivo — o resto é consequência dele.
2. Conferir em três larguras: **360** (celular pequeno), **390** (celular comum), **768**
   (tablet).
3. **Alvo de toque de 44 px** em botão e link de ação — ícone pequeno com área de clique
   pequena não se acerta com o polegar.
4. **Toda tabela larga tem um plano declarado**: vira cartão empilhado no celular, rola
   dentro do próprio container, ou esconde coluna secundária. O que não vale é a página
   inteira rolar para o lado.

Por quê isso vira regra e não bom senso: é o único defeito de interface que **não aparece
para quem desenvolve** — a tela do desenvolvedor tem 1920 px de largura e parece perfeita
até o dia em que alguém abre no celular na frente de um cliente. Barato de manter enquanto é
hábito por entrega; caro quando vira mutirão de correção em quarenta telas.

## 11. Agentes de qualidade contínua (papéis, não nomes fixos)

Um ciclo repetível de melhoria, tela a tela, com papéis especializados que podem ser
subagentes de IA ou etapas de um pipeline de CI:

| Papel | Função |
|---|---|
| **Verificador de tela/rota** | Smoke test: abre, confere resposta de sucesso, sem exceção, mede tempo. Somente leitura. |
| **Comparador com referência** | Quando existe um sistema legado/de referência a substituir: aponta lacuna de campo ou funcionalidade. |
| **Revisor técnico** | Bugs, consultas N+1, segurança, validação, convenções do projeto. |
| **Refinador de interface** | Consistência visual com a identidade do projeto, estados vazio/carregando/erro, responsividade, acessibilidade. |
| **Orquestrador** | Conduz o ciclo: diagnóstico (papéis acima em paralelo) → consolidação por gravidade → correção de baixo risco → reverificação → registro em `docs/`. |

Regra que atravessa todos os papéis: **nunca mutação em registro real durante verificação**
— usar registro descartável, credencial de leitura, ou ambiente isolado. Cada entrega
corrigida vira um commit descritivo, nunca um lote silencioso.

## 12. Adaptando esta base para outra stack

| Conceito | Laravel/PHP (origem) | Node/Nest | React/SPA (frontend) |
|---|---|---|---|
| Módulo | `nwidart/laravel-modules`, PSR-4 por pasta | Nest `Module` por domínio, monorepo (Nx/Turborepo) | Feature folder / route-based code splitting |
| Escopo de tenant | Global scope no Eloquent + trait | Interceptor/middleware injetando filtro no ORM (Prisma middleware, TypeORM subscriber) ou RLS no Postgres | Nunca decide o tenant; só exibe o que a API já filtrou |
| Permissão | `spatie/laravel-permission` (teams) | CASL, ou guard próprio com claim de tenant no JWT | Esconde/mostra por cortesia; nunca é a fonte da verdade |
| Validação de escrita | FormRequest | DTO + `class-validator`/Zod/Joi no boundary do controller | Validação de formulário é UX; repetir no servidor sempre |
| Fila/assíncrono | Jobs do Laravel, classe base injeta contexto de tenant | BullMQ/Nest Queues, mesma exigência: contexto de tenant serializado no payload do job | — |
| Documento vivo do projeto | `CLAUDE.md` na raiz | Idem — mesmo arquivo serve para qualquer agente de IA que abra o repositório | Idem |
| Manifesto de módulo | `module.json` do pacote | `module.config.ts` próprio, ou metadata do `@Module()` | `routes.config.ts` com o mesmo formato de menu/ação |

O que **não muda** trocando de stack: os princípios das seções 1 a 4 (núcleo sem regra de
negócio, isolamento automático de tenant, ação como unidade de permissão, três formas de
módulo). O que muda é só o mecanismo de imposição.

## 13. Identidade visual

A identidade visual — paleta, tipografia, densidade, componentes, navegação, modo escuro —
está em [`IDENTIDADE-VISUAL-BASE.md`](IDENTIDADE-VISUAL-BASE.md), como sistema de tokens
independente de framework (funciona com Bootstrap, Tailwind, CSS puro, ou styled-components).
Trate a paleta de exemplo daquele arquivo como **placeholder**: as regras de contraste,
modo escuro e densidade são o que se mantém; os tons exatos são de cada marca.

## 14. Como nasce um módulo novo (checklist)

1. Criar a pasta do módulo na estrutura padrão (seção 6).
2. Preencher o manifesto (seção 5): chave, menu, ações, escopo.
3. Migrations/schema com o prefixo do módulo e a coluna de tenant.
4. Aplicar o mecanismo de escopo automático de tenant nos modelos/entidades do módulo.
5. Escrever as telas/endpoints seguindo a identidade visual e o checklist de responsividade.
6. Rodar a sincronização de permissões — o núcleo descobre o módulo sozinho e publica as
   ações; nenhum arquivo do núcleo é tocado.
7. Cobrir com teste: isolamento de tenant, e que a tela/endpoint abre para quem pode e fecha
   para quem não pode.
