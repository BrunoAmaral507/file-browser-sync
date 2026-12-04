# Arquivos sob demanda no computador ("Só baixar o que eu abrir")

## Contexto
O Syncthing sempre baixa tudo da pasta. Quem tem mais arquivos no servidor do que espaço no
notebook precisava de algo como os "arquivos virtuais" do ownCloud/Nextcloud. Em 2026-10-23 o
usuário escolheu o modelo do ownCloud 10 no Linux (opção B), em vez de um disco virtual FUSE
(opção A).

## Decisão
- Por pasta, escolhido ao adicionar ("Baixar neste computador: Tudo / Só o que eu abrir") ou
  depois pelo menu ⋮ da pasta. O estado é **deste computador** (`<homeDir>/on-demand/<folderId>.json`),
  nunca do servidor.
- O que está só no servidor aparece como marcador `nome.ext.fbsync` (texto curto com o caminho
  original e o tamanho, data do arquivo do servidor). Dois cliques → o app baixa e abre.
- Mecanismo: as regras **locais** do Syncthing do computador (`.stignore`, `/rest/db/ignores`):
  `*.fbsync`, `!/<pasta fixada>`, `!/<arquivo mantido>`, `*`. Testado com dois Syncthing reais
  (rt/t13.py) e ponta a ponta contra o servidor (`test/on_demand_integration_test.dart`):
  arquivo ignorado não baixa nem sobe; apagar a cópia de um ignorado não apaga no servidor;
  `!/Docs/a.pdf` antes de `*` baixa só ele (cria a pasta-mãe) e edições dele sobem.
- Conferência a cada 10 s e após eventos de índice do Syncthing local (o Dart não vigia
  subpastas no Linux — `Directory.watch(recursive: true)` só vê a raiz):
  - arquivo novo no servidor → marcador; real aqui sem regra → entra nas regras (criado aqui ou
    terminou de baixar);
  - marcador apagado → apaga no servidor (Lixeira); **mais de 10 de uma vez** → espera
    "Apagar no servidor"/"Restaurar" no cartão da pasta;
  - marcador movido/renomeado (o conteúdo diz o caminho original) → move no servidor;
  - sem `.stfolder` → não faz nada (disco pode ter sumido).
- "Liberar espaço" só apaga a cópia daqui se o Syncthing confirma que o servidor tem
  **essa** versão (`/rest/db/file`: hash local = global e o servidor na `availability`), e só
  depois que o motor já trata o caminho como ignorado.
- "Manter sempre neste computador" (pasta) = `!/pasta`: baixa tudo dela, inclusive o que chegar.
- Duplo clique: tipo MIME `application/x-file-browser-sync-placeholder` + `.desktop` oculto,
  gravados por usuário em `~/.local/share` na abertura (`registerPlaceholderType`, vale para
  .deb, AppImage e build de desenvolvimento). O runner nativo usa `G_APPLICATION_HANDLES_OPEN`:
  o arquivo vai para a instância que já roda (mesmo escondida) pelo canal `fbsync/window`
  (`openFiles`; os que chegam antes do Dart ouvir ficam em `takePendingOpens`).

## Por quê
Reaproveita o motor que já existe (edição sobe só os blocos alterados, Samba continua visto
na hora) e fica no lugar que a pessoa escolheu. A alternativa FUSE exigiria escrever a
gravação pela API e cache do zero.

## Descartado / limites
- Disco virtual FUSE (opção A): mais trabalho, nomes normais, mas edição fora do Syncthing.
- O nome muda (`.fbsync`), programas não abrem o marcador direto, sem miniatura.
  **O app Windows (2026-10-26) ficou com o mesmo esquema `.fbsync`**, com a associação registrada
  em `HKCU\Software\Classes` — e com as mesmas limitações. A Cloud Files API (o equivalente nativo
  do Windows: nome normal, download transparente) segue como possibilidade futura, não descartada;
  ver `docs/decisoes/app-windows.md`. Detalhe que **só** aparece no Windows: o `.stignore` escapa
  com `|` em vez de `\` (o separador lá), e com o escape errado um arquivo com `[` no nome vira
  padrão e para de ser baixado sem erro — `escapeIgnorePath`/`ignoreEscapeChar`.
- Ícones de estado no Nautilus/Dolphin: extensão futura.
- Pasta vazia criada aqui não sobe (só arquivos entram nas regras).
