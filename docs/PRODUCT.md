# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

A web (Vue 3, `server/frontend/`) é a referência de linguagem visual. Os apps Flutter
(desktop Windows/Linux em `apps/apps/desktop`, Android em `apps/apps/mobile`) seguem a mesma
identidade, derivada da fonte única `design/tokens/tokens.json`. Não adaptam o design por SO.

## Users

Hoje: o próprio dono da instância e alguns amigos, cada um com sua pasta, numa instância
self-hosted cujos discos externos ficam montados em `/mnt`. Usam o produto para navegar e gerenciar
arquivos pela web e para manter pastas do PC e fotos/pastas do celular sincronizadas com o servidor.

Depois: abrir para um público pequeno. Isso inclui usuários não técnicos, que só usam arquivos e
sync, enquanto o admin da instância é técnico.

## Product Purpose

É uma alternativa ao Nextcloud/ownCloud que faz só duas coisas, gerenciar arquivos e sincronizá-los,
e faz as duas bem. O sucesso é o usuário confiar que os arquivos estão no servidor e em todos os
dispositivos, sem precisar pensar no motor por baixo.

## Positioning

- **Leve e rápido**: é um binário Go com bbolt, sem PHP e sem banco pesado. Consome muito menos
  RAM/CPU que o Nextcloud.
- **Arquivos reais no disco**: nada é importado para um blob store. O `Scope` de cada usuário aponta
  para a pasta real em `/mnt`, que continua acessível via Samba ao mesmo tempo.
- **Sync P2P confiável**: o Syncthing roda por baixo, oculto. Isso dá sync contínuo no desktop,
  versionamento e proteção contra disco desmontado ser lido como "apagaram tudo".
- **Simples**: arquivos e sync, sem suíte de apps.
- **Frontend sob controle do dono**: é um fork próprio do filebrowser, então a interface pode ser
  moldada livremente em vez de herdar a de um produto de terceiros.

## Operating Context

- **Web**: navegar, enviar e compartilhar arquivos, e gerenciar pastas sincronizadas, dispositivos
  pareados, conflitos e versões.
- **Desktop**: roda um Syncthing local com sync contínuo de pastas escolhidas.
- **Android**: sincroniza por upload/polling na API do produto, incluindo auto-upload de fotos via
  MediaStore.
- **Admin**: usuários, cotas e estado do motor de sync.
- **Acesso via Windows**: continua pelo Samba, fora do produto.

## Capabilities and Constraints

- Uma instância single-tenant com vários usuários, isolados por dono (`OwnerUserID`). Não é
  multi-tenant.
- Modos de pasta: bidirecional, somente envio e somente recepção.
- Pareamento de dispositivos usa um código opaco de curta duração. O Device ID real nunca aparece
  para o usuário.
- A cota por usuário é aplicada pela aplicação.
- O vocabulário e a mecânica do Syncthing nunca aparecem para o usuário: o produto traduz pastas,
  dispositivos, progresso e conflitos para termos próprios.
- O frontend web é um fork do filebrowser. O reskin retinta as variáveis CSS que já existem
  (`docs/decisoes/reskin-web.md`) a partir de `design/tokens/tokens.json` (light/dark). Arquivos de
  tokens gerados nunca são editados à mão.
- A interface é em português (pt-BR) por padrão, usando o i18n do filebrowser.
- Ainda não foi decidido se haverá cadastro aberto, preço ou hospedagem para terceiros.

## Brand Commitments

- O nome exibido ao usuário é **File Browser Sync**, decidido em 2026-10-09. "Levia" é só um
  identificador interno (pacotes, binários, Docker) e nunca aparece na interface.

## Evidence on Hand

- Instância local de teste em Docker (`file-browser-sync`, `localhost:8880`) com usuários e pastas de teste.
- `owncloud-desktop-img/` tem capturas de tela do cliente desktop do ownCloud. É material de
  referência, sem compromisso visual.
- Não existem depoimentos, clientes, benchmarks publicados nem números de uso. Nada disso pode ser
  inventado.

## Product Principles

1. **Confiança acima de tudo**: o estado do sync (em dia, sincronizando, conflito, pausado, disco
   ausente) precisa ser sempre legível e honesto. O produto nunca esconde um problema que pode
   custar arquivos.
2. **Poucas coisas, bem feitas**: cada tela nova deve justificar o espaço que ocupa. Recursos de
   suíte de escritório ficam fora.
3. **O motor some**: o usuário pensa em "minhas pastas" e "meus dispositivos", nunca em Syncthing,
   IDs ou portas.
4. **Leveza também na interface**: a UI respeita o argumento de performance do produto, sem peso
   desnecessário de assets, fontes ou animação.
5. **Uma identidade, três telas**: web, desktop e Android parecem o mesmo produto.
