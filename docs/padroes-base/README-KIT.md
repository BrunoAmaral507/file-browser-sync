# Kit de Padrões de Projeto — Guia de Uso

> Este kit nasceu de um projeto real (uma plataforma modular multiempresa) e foi
> generalizado para ser reaproveitado em **qualquer projeto novo ou existente**, de
> qualquer stack ou domínio. Os três primeiros arquivos já eram genéricos por construção;
> o que este guia acrescenta é o quarto arquivo (revisão/análise) e a explicação de como os
> quatro se encaixam num ciclo de vida único.

## Onde colocar os arquivos no repositório

Estes 5 arquivos são **material de referência reaproveitável** — não mudam de projeto para
projeto — então não vão soltos na raiz junto com o código. Coloque-os juntos em
`docs/padroes-base/` (os links entre eles são relativos, então continuam funcionando em
qualquer pasta, desde que fiquem no mesmo lugar):

```
projeto/
├── CLAUDE.md / AGENTS.md          ← raiz, sempre — convenção de ferramentas de agente
├── docs/PADROES_DO_PROJETO.md          ← raiz — gerado/atualizado por REVISAO-DE-PROJETO.md
├── docs/
│   ├── padroes-base/              ← este kit, igual em qualquer projeto
│   │   ├── README-KIT.md
│   │   ├── BASE-DE-PROJETO.md
│   │   ├── IDENTIDADE-VISUAL-BASE.md
│   │   ├── INICIO-DE-PROJETO.md
│   │   ├── PUBLICACAO-NO-GITHUB.md
│   │   └── REVISAO-DE-PROJETO.md
│   ├── arquitetura.md             ← específico do projeto, referencia o kit acima
│   ├── decisoes.md (+ decisoes/<tema>.md)
│   └── roadmap.md
└── core/ | dominio/ | modulos/ ...
```

`CLAUDE.md`/`AGENTS.md` fica na raiz porque ferramentas de agente escaneiam esse local
automaticamente — isso não é negociável. `docs/PADROES_DO_PROJETO.md` também fica na raiz, ao lado
dele. O resto do kit não precisa estar num lugar "descoberto automaticamente" — ele é lido
sob demanda (quando alguém aponta `INICIO-DE-PROJETO.md` ou `REVISAO-DE-PROJETO.md` para o
agente), então uma subpasta de `docs/` é o lugar certo.

## Os quatro arquivos e quando abrir cada um

| Arquivo | Papel | Quando usar |
|---|---|---|
| [`BASE-DE-PROJETO.md`](BASE-DE-PROJETO.md) | Arquitetura: multi-tenancy, formas de módulo, controle de acesso, segurança, fluxo de entrega. Regras universais, independentes de stack. | Referência contínua — antes de criar pasta, tabela, rota ou permissão nova. |
| [`IDENTIDADE-VISUAL-BASE.md`](IDENTIDADE-VISUAL-BASE.md) | Design: tokens de cor, tipografia, densidade, componentes, modo escuro, navegação, responsividade. Regras universais; a paleta de exemplo é placeholder. | Referência contínua — antes de qualquer decisão visual nova. |
| [`INICIO-DE-PROJETO.md`](INICIO-DE-PROJETO.md) | Roteiro de perguntas para o agente fazer **antes** de escrever a primeira linha de código de um projeto novo (stack, multi-tenant ou não, domínio, marca). | Uma vez, no início de cada projeto novo. |
| [`PUBLICACAO-NO-GITHUB.md`](PUBLICACAO-NO-GITHUB.md) | Como o repositório se organiza no GitHub: README/CHANGELOG/SECURITY em português com irmão `.en.md`, arquivos da raiz, `docs/`, versão única, commits, tag, Release e Docker Hub. | A cada versão publicada, e ao montar o repositório de um projeto novo. |
| [`REVISAO-DE-PROJETO.md`](REVISAO-DE-PROJETO.md) | Prompt de code review completo e exaustivo (100% do código), roteiro de testes manuais, sugestões de melhoria, e geração/atualização do `docs/PADROES_DO_PROJETO.md`. | Quantas vezes forem necessárias, com o projeto já tendo código — auditoria inicial, revisões periódicas, antes de um release grande. |

Os dois primeiros são **consultados**, não executados como prompt — são a referência que os
outros dois arquivos apontam. Os dois últimos são **prompts de ação**: colar no início de uma
conversa com o agente, no repositório do projeto em questão.

## Ciclo de vida de um projeto usando o kit

```
1. CRIAÇÃO           →  cole INICIO-DE-PROJETO.md
   (projeto novo)        (ele lê BASE-DE-PROJETO.md e IDENTIDADE-VISUAL-BASE.md sozinho,
                          faz as perguntas, registra as decisões em CLAUDE.md/AGENTS.md
                          do projeto específico)

2. PADRONIZAÇÃO      →  nasce como resultado do passo 1 e é atualizado no passo 3
   (documento vivo)      docs/PADROES_DO_PROJETO.md — específico deste projeto, referencia
                          o kit em vez de duplicar as regras universais

3. ANÁLISE /         →  cole REVISAO-DE-PROJETO.md
   CORREÇÃO /            (detecta sozinho se o kit está presente; se estiver, audita
   MELHORIA              conformidade com ele; se não, audita consistência interna;
   (repetível)           sempre atualiza o docs/PADROES_DO_PROJETO.md ao final)
```

O passo 3 se repete ao longo de toda a vida do projeto — não é uma etapa única. É por isso
que ele é um arquivo separado dos dois primeiros: enquanto `BASE-DE-PROJETO.md` e
`IDENTIDADE-VISUAL-BASE.md` não mudam de projeto para projeto, `REVISAO-DE-PROJETO.md` é
reaplicado várias vezes **no mesmo** projeto.

## O que muda de projeto para projeto, e o que não muda

| Arquivo | Muda por projeto? |
|---|---|
| `BASE-DE-PROJETO.md` | Não. Copiar igual em qualquer projeto novo. |
| `IDENTIDADE-VISUAL-BASE.md` | Não na estrutura; a paleta de exemplo é substituída pela marca real de cada projeto, mas as regras (contraste, papel de token, modo escuro) ficam. |
| `INICIO-DE-PROJETO.md` | Não. É o mesmo roteiro de perguntas em qualquer projeto. |
| `REVISAO-DE-PROJETO.md` | Não. É o mesmo checklist de revisão em qualquer projeto. |
| `CLAUDE.md` / `AGENTS.md` | **Sim** — gerado no passo 1, específico do projeto. Não faz parte deste kit, é o output dele. |
| `docs/PADROES_DO_PROJETO.md` | **Sim** — gerado/atualizado nos passos 1 e 3, específico do projeto. Também não faz parte deste kit, é o output dele. |

## Como usar num projeto novo (do zero)

1. Copie os quatro arquivos (`BASE-DE-PROJETO.md`, `IDENTIDADE-VISUAL-BASE.md`,
   `INICIO-DE-PROJETO.md`, `REVISAO-DE-PROJETO.md`) para a raiz do repositório novo.
2. Abra uma conversa com o agente nesse repositório e diga algo como "leia os arquivos de
   base do projeto" ou aponte direto para `INICIO-DE-PROJETO.md`.
3. Responda a rodada de perguntas do Passo 3 daquele arquivo.
4. A partir daí, o projeto já nasce com `CLAUDE.md`/`AGENTS.md` e (opcionalmente)
   `docs/PADROES_DO_PROJETO.md` próprios.
5. Quando quiser uma auditoria completa (na entrega de uma fase, antes de um release, ou
   simplesmente periodicamente), cole `REVISAO-DE-PROJETO.md` como prompt.

## Como usar num projeto que já existe (sem o kit)

Só o quarto arquivo é necessário: cole `REVISAO-DE-PROJETO.md` como prompt. O Passo 0 dele
detecta que não há `BASE-DE-PROJETO.md`/`IDENTIDADE-VISUAL-BASE.md` no repositório e ajusta
sozinho os critérios de revisão para consistência interna, deixando isso explícito no
relatório final. Se depois disso fizer sentido adotar o kit inteiro para daqui em diante,
os outros três arquivos podem ser adicionados a qualquer momento — não precisam vir juntos.

## Onde cada arquivo original ficou

Este guia consolida quatro arquivos que já existiam soltos: os três primeiros já eram
escritos como padrão reaproveitável (ambos os arquivos-base trazem no próprio texto a nota
de que a paleta/exemplo é placeholder e que a arquitetura foi generalizada de um projeto
real). O quarto arquivo (`REVISAO-DE-PROJETO.md`) é a generalização do prompt de code review
que antes estava escrito no tom de "este projeto" — a lógica de verificação continua a
mesma, só ganhou o Passo 0 (detecção do kit) e as referências cruzadas de arquitetura/design
que agora conectam a revisão às regras de `BASE-DE-PROJETO.md`/`IDENTIDADE-VISUAL-BASE.md`
quando elas existirem.
