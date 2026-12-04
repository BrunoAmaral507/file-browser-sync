# Idioma e tema nos apps (desktop e Android)

## Contexto

O app desktop nasceu só em português e com o tema seguindo o sistema, sem escolha. Pedido em
2026-10-27: deixar a pessoa escolher o idioma e o tema claro/escuro. Em 2026-10-29 o mesmo foi
feito no Android, para os três lugares (web, desktop, Android) baterem — ver "No Android" abaixo.

## Decisão

- **Onde**: Conta → Preferências, "Idioma" (Automático / Português / English) e "Tema"
  (Automático / Claro / Escuro). Muda na hora, sem reiniciar. Fica gravado no
  `preferences.json` (`language`: `pt`/`en`/ausente; `themeMode`: `system`/`light`/`dark`), que o
  `main()` lê **antes** do primeiro quadro, para a janela não abrir no tema/idioma errado e trocar
  um instante depois.
- **Automático**: idioma do sistema se for inglês, senão português (`resolveAppLocale`); tema do
  sistema.
- **Textos do app**: gen-l10n do Flutter. Os ARB (`lib/l10n/app_pt.arb`, modelo, e `app_en.arb`)
  são **gerados** por `lib/l10n/merge_parts.py` a partir de `lib/l10n/parts/<área>_{pt,en}.json`;
  editar as partes, nunca os ARB. Widgets usam `context.l10n` (reconstroem ao trocar);
  código sem `BuildContext` (notificações, bandeja, serviços) usa `appStrings`, atualizado por
  `applyAppLocale` (`lib/src/l10n/l10n.dart`), que o `main()` chama a cada troca.
- **Textos compartilhados** (`lv_api_client`: `sync_copy.dart`, `friendly_error.dart`): Dart
  puro, sem Flutter, então escolhem a versão por `LvCopyLanguage.current`, que o
  `applyAppLocale` de cada app troca junto.
- **Tema**: só a escolha. O tema escuro (`LvTheme.dark`) já existia, com contraste revisado.

## No Android (2026-10-29)

A mesma máquina, **duplicada de propósito**: `apps/mobile` ganhou o seu `lib/l10n/` (partes +
`merge_parts.py`), o seu `lib/src/preferences/` e o seu `lib/src/l10n/l10n.dart`, com os mesmos
nomes e o mesmo `preferences.json`. Não foi promovida para um pacote compartilhado porque o que
seria compartilhado é código gerado por app (as chaves são diferentes) — sobraria uma dependência
a mais para economizar ~80 linhas.

Três diferenças, todas de plataforma:

- **Onde fica**: o Android não tem aba Conta. Preferências é uma rota própria
  (`/preferencias`), aberta pelo menu `⋮` de Arquivos — o único menu "da conta" que o app tem — e
  empilhada com `context.push`, para o voltar do Android funcionar sozinho.
- **Forma**: lista (`ListTile` + diálogo de opções), não o `DropdownButton` em linha do desktop,
  que fica apertado no celular.
- **Segundo plano**: o isolate do WorkManager não tem os providers do app, então
  `backgroundSyncCallbackDispatcher` lê o `preferences.json` e chama `applyAppLocale` no começo de
  cada passada. Sem isso a notificação de falha sairia sempre em português. O Android guarda o
  **nome do canal** de notificação na primeira criação: trocar o idioma depois renomeia o título e
  o corpo, não o canal — limite aceito.

## Por quê

- gen-l10n é o caminho padrão do Flutter: plurais/parâmetros ICU e as traduções do próprio
  Material (seletores, menus de texto) de graça.
- As partes por área deixam várias pessoas traduzirem telas diferentes sem disputar o mesmo
  arquivo; chave repetida entre partes é erro no merge.

## Fica de fora

- Mensagens que já chegam prontas do servidor (o servidor responde no idioma dele).
- O instalador do Windows e a descrição do tipo `.fbsync` no registro (o app compara esse texto
  com o `reg query` a cada início; traduzir reescreveria o registro sempre que o idioma mudasse).
- O `.desktop` do Linux não depende do app: tem `Name[en]`/ações em inglês e o GNOME escolhe pelo
  idioma do sistema.

## Descartado

- Pôr o l10n/preferências num pacote compartilhado entre os dois apps: ver "No Android".
- Mais idiomas (espanhol): cada texto novo teria de entrar em três arquivos.
