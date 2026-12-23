# Novidades

**Português** · [English](CHANGELOG.en.md)

## 1.0.20 — 2026-12

Só os apps (computador e Android). O servidor não muda.

- **Android**: ao entrar com o endereço errado, a mensagem agora diz para conferir
  o endereço. Os itens abaixo são do app do computador.
- **Botões e campos de texto** têm agora a mesma altura em todas as telas.
- **Tela de login**: cabe na janela mesmo com avisos de erro, sem rolagem.
  Com o endereço errado, a mensagem agora diz para conferir o endereço.
- **"Na sua conta, em outros aparelhos"** começa sempre retraída.
- No aviso de arquivos apagados, o botão **Restaurar** voltou a ser legível.

## 1.0.19 — 2026-12

Só os apps (computador e Android). O servidor não muda.

- **Android**: para sincronizar uma pasta nova, você escolhe o lugar no servidor
  **navegando pelas pastas**, em vez de digitar o caminho. Dá para usar uma que
  já existe ou criar uma nova ali mesmo.
- **Android**: cada pasta mostra **onde ela está no servidor**.
- **Pasta renomeada pela web**: o endereço novo aparece sozinho nos dois apps, em
  até cerca de um minuto.

## 1.0.18 — 2026-12

Servidor (web), app do computador (Windows e Linux) e Android. Versão de
correções: vale atualizar todos.

- **Renomear ou mover uma pasta sincronizada** pela web não para mais a
  sincronização: os aparelhos continuam ligados e não baixam nada de novo. O
  nome antigo fica reservado enquanto a pasta for sincronizada.
- **Android**: vários casos em que a sincronização podia perder ou apagar
  arquivos foram corrigidos (cartão SD trocado, conflito, envio recusado,
  arquivo editado durante a sincronização). Uma falha agora aparece como erro,
  não como "Em dia".
- **App do computador**: **Arquivos virtuais** e "Não baixar neste
  computador" não apagam mais nada no servidor por engano, e a sincronização
  volta sozinha se o motor cair.
- **Servidor**: um envio interrompido nunca estraga o arquivo que ia
  substituir; pastas pausadas também guardam versões e Lixeira; restaurar um
  backup volta a funcionar.
- **Segurança**: "Pode ver" é garantido pelo servidor, trocar a senha encerra
  as outras sessões, e uma conta excluída para de sincronizar.
- **Web**: enviar arquivos vazios funciona, o editor pergunta antes de sair com
  texto não salvo e não depende mais de um site externo.

Depois de trocar a senha, os apps pedem para entrar de novo.

## 1.0.17 — 2026-12

Só o servidor (web). Os apps continuam na 1.0.15.

- **Tamanho das pastas** na lista aparece mais rápido: um pedido só por pasta
  aberta (antes era um por subpasta), e o servidor lembra os tamanhos já
  calculados até algo mudar nelas.
- Enquanto um tamanho é calculado, aparece um **círculo girando** no lugar do
  número.

## 1.0.16 — 2026-12

Só o servidor (web). Os apps continuam na 1.0.15.

- **Sincronização** na web atualiza sozinha, sem F5: uma pasta adicionada pelo
  app aparece na lista em segundos, e o que falta sincronizar (e a última
  alteração) acompanha o progresso.

## 1.0.15 — 2026-12

App do computador (Windows e Linux) e Android. O servidor continua na 1.0.12.

- **Lixeira** com milhares de itens: rolar não trava mais o app, e
  **Esvaziar lixeira** mostra um aviso enquanto o servidor apaga, em vez de
  deixar a lista toda cinza (computador e Android).
- App do computador: pasta recém-adicionada mostra o que este computador está
  fazendo (por exemplo, **Verificando alterações**) em vez de "Em dia" nos
  primeiros segundos.
- App do computador, **Adicionar pasta**: **Opções avançadas** abrem de cima
  para baixo, sem as opções aparecerem antes da área abrir.

## 1.0.14 — 2026-12

Só o app do computador (Windows e Linux). O servidor continua na 1.0.12 e o
Android na 1.0.13.

- **Adicionar pasta** cabe na janela sem rolar: o **Modo** foi para
  **Opções avançadas** (o padrão continua **Enviar e receber**).
- O botão que escolhe onde a pasta fica no servidor agora se chama
  **Escolher local…**, com **Local:** ao lado.

## 1.0.13 — 2026-12

App do computador (Windows e Linux) e Android. O servidor continua na 1.0.12.

- App do computador, **Adicionar pasta**: no servidor você escolhe **onde** a
  pasta fica (**Onde fica…**) e digita o **nome** dela, como no "Salvar como".
  Antes era um caminho só, que parecia "a pasta onde esta vai ficar dentro".
  Uma pasta que já tem outras sincronizadas dentro (como `Jogos/Online`) pode
  ser escolhida como lugar; a nova fica ao lado delas.
- Android: a **Lixeira** com muitos itens abre rápido (monta só as linhas que
  aparecem na tela).

## 1.0.12 — 2026-12

Só o servidor (web). Os apps continuam: computador 1.0.11, Android 1.0.0.

- **Lixeira** com muitos itens abre rápido: mostra 200 por vez, com
  **Mostrar mais** no fim (antes desenhava tudo de uma vez — com dezenas de
  milhares de arquivos, a aba travava por segundos).
- Abrir uma pasta de fotos ou vídeos num disco externo ficou mais rápido: o
  servidor não abre mais cada arquivo só para saber o tipo quando a extensão
  já diz.

## 1.0.11 — 2026-12

Só o app do computador (Windows e Linux).

- Ícone da bandeja: o amarelo de **Conectando ao servidor…** ao abrir o app
  some em segundos (confere de novo a cada 10 s nesse estado, em vez de a
  cada minuto).

## 1.0.10 — 2026-12

Só o app do computador (Windows e Linux).

- Pasta parada neste computador: o cartão diz **o motivo** em vez de "Em dia"
  ou só "Erro" — por exemplo, pouco espaço livre no disco do sistema, onde o
  app guarda o índice da sincronização.

## 1.0.9 — 2026-12

Só o app do computador (Windows e Linux).

- A janela não fica menor que **1000 × 800** (era 900 × 640), para
  **Adicionar pasta** caber inteiro, com as opções avançadas, sem rolar.
- Em telas mais baixas que isso, o diálogo mostra a barra de rolagem sempre,
  indicando que há mais opções embaixo.

## 1.0.8 — 2026-12

Servidor (web) e app do computador.

- Web e app do computador mostram o **tamanho das pastas**, não só dos
  arquivos. Na web cada pasta é medida ao aparecer na tela (duas por vez); se
  a conta passar de 8 s, o número vem com "+".
- Web no computador: clicar de novo na pasta selecionada a desmarca.
- Web no celular: o círculo de seleção vazio não fica mais preso na pasta
  depois de desmarcar ou de passar o dedo.

## 1.0.7 — 2026-12

Só o app do computador (Windows e Linux).

- Conflito de um arquivo que foi apagado depois: os botões passam a ser
  **Deixar apagado** (a cópia vai para a Lixeira) e **Restaurar a cópia**, e
  **Resolver todos → mais recente** o deixa apagado em vez de pular.

## 1.0.6 — 2026-12

Só o app do computador (Windows e Linux).

- Conflitos: botão **Resolver todos**, para ficar com a versão mais recente de
  cada um, com as editadas neste computador ou com as editadas em outro lugar.
  Conflito cuja origem não dá para saber fica para a pessoa escolher.

## 1.0.5 — 2026-12

Só o app do computador (Windows e Linux).

- A barra de progresso continua de onde estava ao sair da aba Sincronização e
  voltar; antes recomeçava do zero.

## 1.0.4 — 2026-12

Só o app do computador (Windows e Linux); o servidor continua na 1.0.3 e o
Android na 1.0.0.

- Depois que o servidor é reinstalado (mesmo endereço, identidade nova), o app
  se pareia de novo sozinho. Antes ele pulava o pareamento, o servidor recusava
  o computador e nada subia.
- Quando o computador não consegue se conectar ao servidor, a pasta mostra
  "Sem conexão com o servidor" em vez de "Em dia".

## 1.0.3 — 2026-12

Só servidor e web; os apps continuam na 1.0.0.

- A letra do usuário no círculo do cabeçalho fica centralizada (estava um pouco
  acima).
- Novidades e Segurança em português por padrão, com versão em inglês.

## 1.0.2 — 2026-12

Só servidor e web; os apps continuam na 1.0.0.

- O formulário de novo usuário mostra a pasta que será criada (por exemplo
  `/filebrowser-sync/ana`), em vez de um genérico "será gerada automaticamente".
- `filebrowser config set --userHomeBasePath <pasta>` define onde ficam as
  pastas geradas dos usuários (antes, só o admin pela web podia mudar).

## 1.0.1 — 2026-12

Só servidor e web; os apps continuam na 1.0.0.

- Criar usuário pede a senha duas vezes e não salva enquanto as duas forem
  diferentes.
- Regras por usuário: o botão agora é "Criar regra", alinhado às regras acima, e
  no celular cada regra quebra a linha em vez de empurrar o botão de excluir
  para fora do cartão.
- O `compose.yaml` usa a imagem publicada (`brunoamaral507/file-browser-sync`)
  em vez de compilar; README em português por padrão (`README.en.md` em inglês).

## 1.0.0 — 2026-12

A primeira versão pensada para outras pessoas além do autor. Servidor, app do
Windows 1.0.0, app do Linux 1.0.0 e app do Android 1.0.0.

**Segurança**
- Servidor e Syncthing compilados com Go 1.26.11, dependências Go e web
  atualizadas: o `govulncheck` não acha nada alcançável, e o `pnpm audit`, um
  item de gravidade baixa.
- Syncthing atualizado de 2.1.3 para 2.1.7 (correções em pastas só de
  recebimento, na validação de mensagens do protocolo e no banco de dados); as
  duas correções deste projeto seguiram sem mudança.
- Os apps não caem mais sozinhos para `http://` quando o `https://` falha num
  servidor fora da rede local (alguém no meio poderia forçar isso e ler a
  senha). Digitar `http://` para um servidor assim mostra um aviso no login.

**Android**
- Arquivos grandes: envios que continuam de onde pararam (ao fechar o app,
  perder a rede ou apagar a tela), com notificação de progresso e aviso de
  "sincronização concluída".
- Abrir o app sincroniza na hora; um envio em segundo plano passa para o app.
- Um arquivo apagado ou alterado durante o envio interrompe o envio em cerca de
  um segundo, sem erro.
- A cópia para uma pasta grava com um nome escondido e renomeia no fim, então
  fechar o app no meio nunca deixa um arquivo cortado para ser enviado. As
  sobras são limpas sozinhas.
- Progresso do download das atualizações do app.

**Computador**
- Sincroniza pelo endereço HTTPS do servidor quando a porta de sincronização
  não está acessível (sem configurar o roteador).
- Mostra a versão do app na aba Conta.

**Web**
- O logo do cabeçalho leva a Arquivos; no celular uma casinha faz isso, e o
  logo vai para o topo do menu lateral.
- Celular: o menu lateral desliza suave ao abrir e fecha na hora; sem o
  quadrado cinza ao tocar e sem botão aceso depois do toque.
- No topo de Arquivos a casinha solta saiu, e o "Novo" se alinha aos cartões.
- O modo mosaico não corta mais o nome das pastas em monitores largos.

**Documentação**
- README: primeiro acesso, backups, colocar o servidor na internet, instalar os
  apps. `SECURITY.md` para relatos privados de falhas.

As versões anteriores (0.x) eram de desenvolvimento; o histórico delas está no
log do git e em `docs/`.
