# Revisão de Projeto — Prompt de Code Review Completo (reutilizável)

> Companheiro de [`BASE-DE-PROJETO.md`](BASE-DE-PROJETO.md) e
> [`IDENTIDADE-VISUAL-BASE.md`](IDENTIDADE-VISUAL-BASE.md). Este arquivo é o terceiro
> momento do mesmo kit — **criação** (`INICIO-DE-PROJETO.md`) → **padronização**
> (`docs/PADROES_DO_PROJETO.md`, gerado por este próprio prompt) → **análise/correção/melhoria**
> (este arquivo). Funciona em qualquer projeto, com ou sem os outros arquivos do kit
> presentes — a diferença está só no Passo 0 abaixo.
>
> **Como usar:** cole este arquivo inteiro como prompt para o agente, no repositório do
> projeto que quer revisar. Não precisa editar nada — os pontos que dependem do projeto
> (existência do kit de padrões, análise anterior, etc.) são resolvidos pelo próprio agente
> no Passo 0.

---

Preciso de um code review completo e exaustivo deste projeto. A cobertura precisa ser de
**100% do código** — sem amostragem, sem pular arquivos "óbvios" ou "pouco importantes". Se
já existir um relatório de uma rodada anterior deste mesmo tipo de revisão (procure por
`docs/PADROES_DO_PROJETO.md`, `docs/`, ou relatórios salvos), confira antes se os problemas
apontados ali foram corrigidos e trate essa checagem como parte desta rodada — mas isso não
reduz a exigência de cobertura total do zero.

## Passo 0 — Detectar o padrão do projeto (antes de revisar)

Antes de listar arquivos, verifique se este repositório é regido por um kit de padrões
próprio:

1. Existe `BASE-DE-PROJETO.md` e/ou `IDENTIDADE-VISUAL-BASE.md` na raiz (ou em `docs/`)?
2. Existe `CLAUDE.md`/`AGENTS.md` próprio do projeto, com decisões já registradas (stack,
   multi-tenant ou não, entidades do domínio central, paleta escolhida)?
3. Existe `docs/PADROES_DO_PROJETO.md` de uma rodada anterior?

**Se sim** para 1 e/ou 2: trate essas regras como critério adicional de revisão — arquitetura
(multi-tenancy, isolamento automático, forma de módulo, controle de acesso por ação,
convenções de nomenclatura, `origem_sistema`/`origem_id`, segurança) e identidade visual
(papel de cada token de cor, contraste, conversão para modo escuro, componente de tabela,
comportamento de navegação lateral, responsividade) entram nas Partes 1 e 2 do relatório
como itens de **conformidade com o padrão do projeto**, não só como boas práticas genéricas.

**Se não existir nenhum dos três**: prossiga só com os critérios genéricos deste prompt
(seções abaixo) e registre isso explicitamente no relatório final — "projeto sem documento de
padrões próprio; problemas e sugestões avaliados por consistência interna e boas práticas
gerais, não por aderência a um padrão documentado".

Em ambos os casos, o resultado da Parte 5 (documentação de padrões) é sempre o mesmo:
produzir ou atualizar um `docs/PADROES_DO_PROJETO.md` — mas o **conteúdo** dele muda (ver Parte 5).

## Metodologia

1. Liste TODOS os arquivos de código do projeto (use find/grep/glob conforme necessário),
   organizados por diretório/módulo.
2. Analise cada arquivo individualmente, um por um. Não resuma múltiplos arquivos de uma vez
   só "por cima".
3. Ao final, apresente a lista de arquivos efetivamente analisados, para conferência de que
   nada ficou de fora. Se algum arquivo for grande demais ou fora de escopo, diga isso
   explicitamente em vez de simplesmente omitir.
4. Se o projeto for grande, pode dividir em lotes/módulos e ir reportando o progresso, mas
   continue até cobrir 100%.
5. Se houver componentes de interface (telas, componentes visuais, templates,
   CSS/estilos), identifique-os separadamente na listagem inicial, já que eles também vão
   passar por uma revisão visual/UX além da revisão de código.
6. Enquanto analisa, identifique também os fluxos/funcionalidades que dependem de interação
   manual (UI, hardware, integrações externas, permissões do sistema, etc.) para alimentar o
   roteiro de testes da Parte 3.
7. Enquanto analisa, anote oportunidades de recursos, integrações ou mudanças estruturais que
   fariam sentido para o projeto, mesmo que não sejam "problemas" — para alimentar as
   sugestões da Parte 4.
8. Enquanto analisa, identifique os padrões já estabelecidos no projeto (nomenclatura,
   estrutura de pastas, arquitetura, padrões visuais/design) para documentar na Parte 5.
   Verifique também se já existe algum arquivo de documentação de padrões (`CONTRIBUTING.md`,
   `STYLEGUIDE.md`, `docs/PADROES_DO_PROJETO.md`, README com convenções) para atualizar em vez de
   duplicar.

## O que verificar em cada arquivo (código)

- **Bugs lógicos**: condições erradas, off-by-one, edge cases não tratados, race conditions.
- **Segurança**: injeção (SQL/command/etc), secrets/credenciais hardcoded, validação de input
  ausente, autenticação/autorização falha.
- **Tratamento de erros**: exceções não capturadas, falhas silenciosas, recursos não
  liberados (arquivos, conexões, memória).
- **Concorrência/async**: deadlocks, condições de corrida, uso incorreto de async/await ou
  threads.
- **Performance**: loops ineficientes, queries N+1, alocações desnecessárias.
- **Qualidade/manutenibilidade**: duplicação de código, funções excessivamente complexas,
  nomes confusos.
- **Dependências**: pacotes desatualizados ou com vulnerabilidades conhecidas.
- **Testes**: cobertura insuficiente, testes quebrados ou que não testam nada de fato.
- **Consistência com o resto do código**: padrões divergentes do restante do projeto.
- **Se o kit de padrões estiver presente (Passo 0)**: isolamento automático de tenant sem
  filtro manual, forma de módulo correta e sem import cruzado entre módulos, controle de
  acesso verificado por ação (não só escondido na interface), PK própria + referência de
  origem em dado importado, segredo fora do versionamento, cabeçalhos de segurança padrão —
  ou os equivalentes que `BASE-DE-PROJETO.md` do projeto declarar.

## O que verificar em componentes visuais/UI (além do código acima)

Para cada tela, componente ou arquivo de estilo, avalie também:

- **Consistência visual**: espaçamentos, cores, tipografia e tamanhos divergentes do padrão
  usado no resto do app/design system.
- **Responsividade**: quebras em diferentes tamanhos de tela, overflow, elementos cortados ou
  sobrepostos.
- **Acessibilidade**: contraste de cor insuficiente, falta de labels/alt text, elementos não
  navegáveis por teclado, tamanhos de toque pequenos demais.
- **Hierarquia e legibilidade**: uso confuso de tamanhos/pesos de fonte, falta de espaço em
  branco, informação difícil de escanear.
- **Estados da interface**: loading, vazio, erro e sucesso — se existem e se são tratados
  visualmente.
- **Padrões de UX**: fluxos confusos, falta de feedback visual em ações (cliques, envios,
  erros), inconsistência de comportamento entre telas semelhantes.
- **Oportunidades de modernização**: elementos visuais datados, componentes que poderiam usar
  um padrão mais atual do design system (se houver).
- **Se `IDENTIDADE-VISUAL-BASE.md` estiver presente**: papel de cada token respeitado (cor de
  superfície nunca usada como cor de texto e vice-versa), conversão correta para modo escuro
  (dessaturação, não inversão; menu e área de trabalho trocando de profundidade), cor usada
  só para sinalizar estado, tabela como componente (fundo transparente na célula, hover na
  linha inteira, estado marcado por barra lateral e não por banho de cor), comportamento de
  navegação lateral (bloco fixo + gaveta em telas estreitas + `100dvh`).

Essas observações visuais são sugestões de melhoria, não necessariamente "erros" — trate-as
com esse tom no relatório.

## Roteiro de testes manuais

Além da análise de código, gere um roteiro de testes para tudo que não pode ser validado
sozinho (interações de UI, fluxos completos ponta-a-ponta, integrações externas, permissões,
hardware, etc). Regras para esse roteiro:

- Direto ao ponto, sem enrolação — cada passo é uma ação concreta, não uma descrição
  genérica.
- Formato passo a passo numerado: Ação → Resultado esperado.
- Especifique valores exatos quando fizer sentido (ex: "digite 'teste@email.com' no campo
  Email", "clique em Salvar 3 vezes seguidas e verifique se não duplica o registro", "insira
  o valor -1 no campo Quantidade e tente salvar").
- Inclua casos de borda relevantes ao fluxo (campos vazios, valores extremos, cliques
  repetidos, cancelar no meio do processo, perda de conexão, etc), não só o "caminho feliz".
- Se o projeto for multi-tenant (ver `BASE-DE-PROJETO.md`, se presente), inclua
  explicitamente um teste de vazamento entre tenants por funcionalidade sensível (um usuário
  do tenant A não deve ver/editar registro do tenant B trocando apenas o id na URL/payload).
- Organize por funcionalidade/tela (ex: "Login", "Cadastro de Produto", "Checkout").
- Se um teste depender de pré-condição (usuário logado, dado já existente no banco,
  permissão específica), diga isso antes do passo a passo.

Formato de cada item:

```
[Funcionalidade: Nome]
Pré-condição: (se houver)
1. Ação exata → Resultado esperado
2. Ação exata → Resultado esperado
...
```

## Sugestões de recursos e melhorias

Além de apontar problemas, sugira recursos, integrações ou mudanças estruturais que agreguem
valor real ao projeto, com base no que foi observado durante a análise (domínio do app,
público-alvo aparente, funcionalidades já existentes, lacunas notadas). Regras:

- Só sugira o que fizer sentido pelo contexto real do projeto — nada genérico tipo "adicione
  modo escuro" sem justificativa ligada ao que foi observado.
- Para cada sugestão, explique brevemente por que faz sentido dado o que foi analisado (ex:
  "o projeto já trata X e Y separadamente, um recurso Z uniria os dois fluxos e evitaria N
  passos repetidos pelo usuário").
- Separe em dois tipos: (a) melhorias incrementais em recursos já existentes, (b) recursos
  novos que não existem hoje.
- Ordene por relevância/impacto percebido, do mais para o menos relevante.
- Não é necessário estimar esforço de implementação, só relevância e racional.

## Documentação de padrões do projeto

Crie (ou atualize, se já existir) um arquivo `docs/PADROES_DO_PROJETO.md` na raiz do projeto,
para ser consultado sempre que uma mudança grande ou novo recurso for adicionado. **O
conteúdo depende do que o Passo 0 encontrou:**

- **Se `BASE-DE-PROJETO.md`/`IDENTIDADE-VISUAL-BASE.md` estiverem presentes**: não repita as
  regras universais que já estão lá (isolamento de tenant, formas de módulo, papel de cada
  token de cor, regras de modo escuro etc.) — só **referencie** esses arquivos. Documente
  apenas as **decisões concretas deste projeto específico**: stack exata escolhida, se é
  multi-tenant ou não, as entidades do domínio central, os módulos que já existem, os valores
  reais da paleta (hex/tokens), convenções internas de nomenclatura que não estão cobertas
  pelo padrão genérico, e qualquer desvio deliberado do padrão base (com o porquê).
- **Se não existirem**: documente do zero, cobrindo:
  - **Padrões de código/arquitetura**: estrutura de pastas e onde cada tipo de arquivo deve
    ficar; convenções de nomenclatura (arquivos, variáveis, funções, componentes, classes);
    padrões de arquitetura usados (MVC, componentes controlados, camadas de serviço,
    gerenciamento de estado); como erros são tratados (try/catch, logs, mensagens ao
    usuário); padrão de testes (framework, estrutura de arquivos, nomenclatura); convenções
    de commits/branches, se identificáveis.
  - **Padrões visuais/design**: paleta de cores usada (hex/tokens) e seu uso (primária, erro,
    sucesso, aviso); tipografia (fontes, tamanhos, pesos e contexto); espaçamentos e grid;
    componentes reutilizáveis (botões, inputs, cards) e variações; estados visuais (loading,
    erro, vazio, sucesso) e como são resolvidos hoje; breakpoints de responsividade.

Ao final desta parte, informe se o arquivo foi criado do zero ou atualizado, o caminho onde
foi salvo, e se o conteúdo remete a `BASE-DE-PROJETO.md`/`IDENTIDADE-VISUAL-BASE.md` ou foi
inferido do zero.

## Dependências e ambiente (ao iniciar correções/melhorias)

Esta seção vale para quando as correções, melhorias ou novos recursos forem aprovados e a
aplicação efetivamente começar (não durante a fase de análise/relatório). Antes de rodar
qualquer coisa que dependa de uma lib, pacote ou ferramenta:

1. Verifique se a dependência já está instalada no ambiente.
2. Se não estiver, tente instalar usando o gerenciador de pacotes do projeto (npm/yarn/pnpm,
   pip, composer, etc conforme o caso).
3. Se a instalação falhar, exigir permissões elevadas, ou envolver algo fora do escopo do
   projeto (ferramenta de sistema, serviço externo, etc), pare e avise exatamente o que
   precisa ser instalado e o comando sugerido, antes de prosseguir com a correção que depende
   disso.
4. Não pule a correção silenciosamente por falta de dependência — sempre reporte o bloqueio.
5. Nunca instale dependências com versões muito diferentes das já usadas no projeto sem
   avisar, para não gerar conflitos.

## Formato do relatório

### Parte 1 — Problemas de código

Para cada problema encontrado, informe:

- Arquivo e linha exata.
- Severidade (crítico / alto / médio / baixo).
- Descrição do problema.
- Sugestão de correção (não aplicar ainda, só sugerir — revisar junto antes).

### Parte 2 — Sugestões visuais/UX

Para cada sugestão, informe:

- Arquivo/componente/tela afetada.
- Prioridade de impacto (alta / média / baixa) — baseada em quanto afeta a experiência do
  usuário, não em "certo vs errado".
- Descrição do que foi observado.
- Sugestão de melhoria (também sem aplicar ainda — só descrever a mudança proposta).
- Se possível, indicar se é algo pontual (um componente) ou um padrão que se repete em várias
  telas.

### Parte 3 — Roteiro de testes manuais

Lista completa de testes conforme especificado acima, organizada por funcionalidade.

### Parte 4 — Sugestões de recursos e melhorias

Lista de sugestões conforme especificado acima, divididas em "Melhorias incrementais" e
"Recursos novos", cada uma com o racional explicado.

### Parte 5 — Documentação de padrões do projeto

Confirmação de que o arquivo `docs/PADROES_DO_PROJETO.md` foi criado/atualizado, com o caminho do
arquivo e um resumo do que foi documentado (e se remete ao kit de padrões ou foi inferido do
zero).

### Resumo final

- Total de arquivos de código analisados.
- Total de problemas por severidade.
- Total de sugestões visuais por prioridade.
- Total de funcionalidades cobertas pelo roteiro de testes.
- Total de sugestões de recursos/melhorias.
- Confirmação da criação/atualização do arquivo de padrões.
- Se o projeto tinha ou não kit de padrões (`BASE-DE-PROJETO.md`/`IDENTIDADE-VISUAL-BASE.md`)
  — e portanto se a revisão avaliou conformidade com um padrão documentado ou só consistência
  interna.
- Áreas em que há menos confiança de ter coberto totalmente (se houver).
