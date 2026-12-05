# Segurança

**Português** · [English](SECURITY.en.md)

## Como relatar uma falha

Por favor, **não abra uma issue pública** para um problema de segurança. Use o
relato privado do GitHub: aba **Security** do repositório → **Report a
vulnerability**. Conte o que um atacante consegue fazer e como reproduzir.

A resposta vem assim que possível. É um projeto pequeno, sem programa de
recompensa.

## Versões com correção

Só a versão mais recente recebe correções. Os apps oferecem cada versão nova
sozinhos, a partir do seu servidor, então ficar em dia é um toque.

## O que entra

- O servidor (`server/`): a interface web, a API, compartilhamentos e links
  públicos, o túnel de sincronização.
- Os apps do computador e do Android (`apps/`).
- A compilação do Syncthing (`patches/syncthing/`, `scripts/build-syncthing.sh`).
  Um problema no próprio Syncthing deve ir para o
  [projeto Syncthing](https://syncthing.net/security/).

Colocar o servidor na internet sem HTTPS, ou com a execução de comandos ou o
cadastro aberto ligados, é uma escolha de configuração, não uma falha. O README
explica como colocar na internet com segurança.
