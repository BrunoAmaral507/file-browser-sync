# Versões antigas e lixeira: limites definidos pelo admin

## Contexto

Até 2026-10-17 o único limite de versões antigas era "N por arquivo" (padrão 5), escolhido por
pasta. Não havia limite por tempo nem por tamanho, a limpeza só acontecia quando o mesmo arquivo
era escrito de novo, as versões sempre contavam na cota do usuário e não existia lixeira: apagar
um arquivo dentro de uma pasta sincronizada já o guardava em `.stversions`, mas não havia tela de
"arquivos apagados". O usuário pediu limites configuráveis (por arquivo, por tempo, por espaço,
por total), a escolha de contar ou não na cota, e uma lixeira com limites parecidos.

## Decisão

- Uma política (`server/retention`) com quatro limites — versões por arquivo, dias, bytes
  totais por usuário, versões totais por usuário — e "contam na cota". 0 = sem limite; por
  arquivo é sempre pelo menos 1.
- Padrão do servidor definido pelo admin (Administração → Sincronização) e exceção opcional por
  usuário (formulário do usuário, junto da cota). A pasta não escolhe mais nada.
- **A lixeira é o mesmo depósito**: arquivos apagados já ficam em `.stversions`; a "Lixeira"
  lista as versões cujo original não existe mais, com Restaurar, Excluir definitivamente e Esvaziar. Os
  mesmos limites valem.
- Um limpador próprio (`sync/versionprune.go`) aplica tudo, das mais antigas para as mais novas;
  o Syncthing recebe `keep` e `cleanoutDays` para respeitar o que ele mesmo arquiva.
- Apps (desktop) só mostram a regra e o uso; configurar é só na web, pelo admin.

## Por quê

- Um depósito só evita duplicar arquivos e regras: o que já era guardado como versão ao apagar
  continua sendo; a lixeira passa a ser uma forma de achar isso.
- Limites por usuário (não por pasta) protegem o disco de verdade e são o que um admin consegue
  administrar; por pasta, cada usuário escolheria e o total ficaria imprevisível.
- "Mais antigas primeiro" e "nunca em pasta pausada/sem marcador" seguem as garantias que o
  projeto já tem contra perder dados por engano (disco desmontado).

## O que foi descartado

- **Lixeira separada** (outro diretório, regras próprias, também para o que é apagado fora das
  pastas sincronizadas): mais completa, mas dobra o código e as regras para o mesmo arquivo.
- **Configuração no app**: limites são decisão de quem administra o disco; o app mostraria
  controles que o usuário comum não deve mexer.
- **Versioner "staggered" ou "trashcan" do Syncthing**: não cobrem total por usuário nem as
  versões que o próprio filebrowser arquiva (`ArchiveBeforeWrite`).

## Atualização (2026-10-19): lixeira também fora das pastas sincronizadas

Testando com um usuário sem pastas sincronizadas, um arquivo apagado pela web sumia de vez e
não aparecia na Lixeira. Agora toda exclusão pela web vai para a Lixeira: dentro de pasta
sincronizada como antes; fora, no `.stversions` da raiz do usuário (mesma convenção, mesmo
limpador, mesmos limites), listado como "Meus arquivos" e restaurado sem passar pelo Syncthing.
A confirmação de apagar diz que vai para a Lixeira. Como a Lixeira conta na cota (quando as
versões contam), apagar não libera espaço até esvaziar — a mensagem de cota cheia já orienta a
esvaziar a Lixeira.

## Atualização (2026-10-19): cota cheia segura a pasta em vez de pausar

A primeira versão do monitor de cota pausava as pastas que recebem dados. Pausada, nem uma
exclusão feita no computador chegava ao servidor — o usuário precisava ir à web para liberar
espaço. Agora a pasta fica **segurada**: o Syncthing do servidor roda como `sendonly`, e o próprio
servidor aplica só as exclusões que os aparelhos fizeram (lidas de `/rest/db/need`), guardando cada
arquivo na Lixeira. O que foi adicionado ou alterado espera até o uso cair abaixo de 98%. Esvaziar a
Lixeira pela aba do app libera o espaço sem passar pela web.

Descartado: só avisar (apagar ficava impossível pelo computador); apagar sem guardar na Lixeira
quando a cota está cheia (perda de dado sem chance de volta). Experimental: depende de o rescan do
servidor fechar o "need" sem gerar conflito — confirmado no teste com dois Syncthing reais e ao vivo.
