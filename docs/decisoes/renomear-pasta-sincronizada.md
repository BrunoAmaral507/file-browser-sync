# Renomear uma pasta sincronizada sem remover a sincronização (2026-12-22)

## Contexto

O servidor guarda o endereço de cada pasta sincronizada. Renomeá-la pela web deixava o endereço
apontando para o nada: lia como disco desmontado e a sincronização parava em todos os aparelhos.
Por um tempo a saída foi recusar o rename.

## Decisão

`Service.MoveSynced` (`server/sync/movefolder.go`) pausa a pasta no Syncthing, grava a intenção,
renomeia no disco, leva junto os compartilhamentos e o registro, e só então diz ao Syncthing o
endereço novo. O endereço antigo fica reservado enquanto a pasta existir: responde 503.

## Por quê

- O Syncthing reconhece a pasta pelo ID, não pelo caminho: o índice continua valendo e os aparelhos
  não transferem nada. Por isso o rename nunca copia (uma cópia muda as datas de tudo).
- Um celular no meio de uma passada ainda usa o endereço antigo. Um envio aceito ali recriaria a
  pasta velha, e na passada seguinte ele apagaria a própria cópia, achando que o arquivo sumiu do
  servidor. Todas as versões instaladas leem 503 como "sem conexão": guardam o que têm e voltam com
  o endereço novo. Nenhum app precisou mudar.
- A intenção gravada antes permite terminar ou desfazer depois de uma queda: o `.stfolder` diz de que
  lado a pasta ficou, e o monitor de disco acerta o resto em até um minuto.

## O que foi descartado

- **Reservar o nome antigo só por um tempo**: um celular desligado por semanas voltaria com ele.
- **Seguir um rename feito por fora** (Samba): o servidor não tem como saber para onde a pasta foi.
- **Mostrar quais aparelhos usam cada pasta**: exige que os dois apps informem o servidor.

## Limites

- Pasta antiga recriada por fora (Samba, direto no disco) escapa da reserva para listagens.
- Uma cópia (ou uma mudança de lugar que vira cópia: outro disco, pasta que já existe) feita pela web
  para dentro da pasta, em andamento na hora do rename, é recusada e o que ela gravou no endereço
  antigo é desfeito (`undoCopyAtFormerPath`); a origem fica. O que já tinha chegado antes do rename
  vai junto com a pasta para o endereço novo.
- O pedaço de um envio pego pelo rename é apagado na hora (`removeMovedTemp`). O de um envio parado
  entre dois pedaços sai quando o envio expira (15 min na web, 24 h nos apps) ou é refeito.
- Links públicos não acompanham o rename, como em qualquer pasta.
