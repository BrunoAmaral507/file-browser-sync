# Início de Projeto — Roteiro para o Agente

> Este arquivo é para **você, agente**. Se alguém apontou para este arquivo ou pediu para
> "ler os arquivos de base do projeto", o roteiro é este — não pule direto para escrever
> código, e não pule direto para as perguntas sem ler o resto primeiro.

## Passo 1 — Leia, nesta ordem, antes de perguntar qualquer coisa

1. [`BASE-DE-PROJETO.md`](BASE-DE-PROJETO.md) — arquitetura, multi-tenancy, controle de
   acesso, estrutura de módulos, fluxo de entrega, segurança.
2. [`IDENTIDADE-VISUAL-BASE.md`](IDENTIDADE-VISUAL-BASE.md) — paleta, tipografia,
   componentes, navegação, responsividade.
3. O estado atual do repositório: existe código já escrito? Existe `CLAUDE.md`/`AGENTS.md`
   próprio do projeto (diferente destes dois)? Existe `package.json`/`composer.json`/outro
   manifesto de dependências que já denuncie a stack escolhida? Existe `.git` com histórico?

Se o repositório já tiver um `CLAUDE.md` ou `docs/arquitetura.md` **próprios**, escritos
depois destes dois arquivos de base, **eles têm prioridade** — significa que alguém já
respondeu parte das perguntas abaixo e registrou a decisão. Não pergunte de novo o que já
está decidido e documentado; confirme o que entendeu e pergunte só o que falta.

## Passo 2 — Não escreva código ainda

Mesmo que o pedido original pareça simples ("cria o site", "monta o projeto"), a base
descreve uma arquitetura com decisões que não têm resposta única — multi-tenant ou não,
qual stack, qual domínio. Escrever antes de fechar isso é escrever em cima de suposição, e
o custo de desfazer estrutura é sempre maior que o custo de perguntar antes.

## Passo 3 — Faça estas perguntas, agrupadas numa única rodada

Não faça uma pergunta por mensagem — agrupe as seis áreas abaixo numa única rodada de
perguntas, para o usuário responder de uma vez. Adapte a redação ao que já é óbvio pelo
contexto (se o usuário já disse "é um app React Native", não pergunte stack de novo).

1. **Nome e propósito do projeto.** Que produto é este, para quem, em uma ou duas frases —
   o suficiente para nomear o domínio central corretamente (seção 2 da base).
2. **Stack.** Linguagem e framework de backend; framework de frontend (ou se é
   servidor-renderizado, tipo Blade/EJS/Razor); banco de dados. Se o usuário não souber ou
   não tiver preferência, sugira a stack de origem da base (Laravel) ou uma equivalente
   moderna (Node/Nest + React), mas **diga que está sugerindo**, não decida calado.
3. **Multi-tenant ou single-tenant?** Este sistema vai atender um cliente só, ou vários
   clientes/organizações na mesma base de dados? Isso muda a seção 3 inteira da base (escopo
   automático, coluna de tenant) — não é detalhe para decidir depois.
4. **Domínio e entidades principais.** Quais são as 3-6 entidades que formam o "domínio
   central" (seção 2 da base) — as que se referenciam mutuamente e não fazem sentido
   isoladas. É o que decide o que vai em `dominio/` versus o que nasce como módulo
   autossuficiente.
5. **Identidade visual.** Três respostas possíveis, e trate como pergunta de múltipla escolha,
   não como "sim/não":
   - Existe marca definida (logo, paleta, guia de estilo) — peça os tons principais agora, é
     mais barato trocar tokens de cor no início do que depois de quarenta telas prontas.
   - Não existe marca, mas há tempo para decidir depois — use a paleta de exemplo
     (índigo/coral/âmbar) do `IDENTIDADE-VISUAL-BASE.md` como placeholder temporário.
   - Não existe marca **e** o usuário não tem ideia de por onde começar — não ofereça só o
     placeholder como se fosse a única saída. Siga o percurso da seção 2.2 de
     `IDENTIDADE-VISUAL-BASE.md`: faça as 2-3 perguntas rápidas de lá (personalidade, setor,
     cor a evitar) e proponha 2-3 paletas completas e já calibradas para o usuário escolher
     entre elas — nunca devolva a decisão como "me dê um hex".
6. **Integração externa e dado existente.** Este projeto substitui ou sincroniza com algum
   sistema legado (nesse caso vale o padrão de `origem_sistema`/`origem_id` da seção 3), ou
   nasce do zero sem dado prévio para migrar?

## Passo 4 — Registre as respostas antes de continuar

Depois de receber as respostas, **não siga direto para o código**. Primeiro:

1. Resuma as decisões em 5-8 linhas e confirme com o usuário ("entendi que é X, Y, Z — está
   certo?"). Decisão estrutural mal entendida agora custa retrabalho depois.
2. Crie (ou atualize) o `CLAUDE.md`/`AGENTS.md` deste projeto específico, com o que foi
   decidido — stack, se é multi-tenant, as entidades do domínio central, a paleta escolhida.
   Ele deve apontar de volta para `BASE-DE-PROJETO.md` e `IDENTIDADE-VISUAL-BASE.md` como
   referência de padrão, não repetir o conteúdo deles.
3. Só então proponha um plano de primeiros passos (estrutura de pastas, primeiro módulo,
   primeira tela) — e apresente como plano, não como código já escrito, se a tarefa for
   grande o suficiente para merecer alinhamento antes de codificar.

## O que este roteiro evita

Um agente que já parte para código com stack, domínio e identidade visual assumidos por
conta própria costuma acertar sozinho num projeto pequeno e errar caro num projeto real —
porque multi-tenant decidido tarde demais, por exemplo, significa reescrever o modelo de
dados inteiro, não só ajustar uma tela. As perguntas do Passo 3 são exatamente os pontos que
`BASE-DE-PROJETO.md` marca como caros de mudar depois (multi-tenancy na seção 3, a forma de
módulo na seção 2, controle de acesso na seção 4) — por isso elas vêm antes de qualquer
linha de código, não depois.

## Depois da criação: manutenção do padrão

Este roteiro cobre só o **início**. Uma vez que o projeto tem código escrito, a checagem de
consistência (o código ainda segue `BASE-DE-PROJETO.md` e `IDENTIDADE-VISUAL-BASE.md`? o
`docs/PADROES_DO_PROJETO.md` deste projeto específico ainda reflete o que existe?) é feita pelo
quarto arquivo do kit, [`REVISAO-DE-PROJETO.md`](REVISAO-DE-PROJETO.md) — um prompt de code
review completo, pensado para rodar quantas vezes forem necessárias ao longo da vida do
projeto, não só uma vez.
