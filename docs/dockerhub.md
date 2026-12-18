<!-- Texto da página do Docker Hub (brunoamaral507/file-browser-sync).
     Descrição curta (máx. 100 caracteres), no campo "Short description":
     Servidor de arquivos com interface web e sincronização para Windows, Linux e Android.
     O resto, a partir do título abaixo, vai no campo "Repository overview" (Markdown). -->

# File Browser Sync

O seu próprio servidor de arquivos: abra seus arquivos pelo navegador e mantenha
pastas do computador e do celular sincronizadas com ele. Construído sobre o
[File Browser](https://github.com/filebrowser/filebrowser) e o
[Syncthing](https://github.com/syncthing/syncthing).

*Your own file server: a web interface plus two-way sync with Windows, Linux and
Android. Full documentation in English in the repository.*

- **Seus arquivos continuam sendo arquivos**, em pastas comuns nos seus discos —
  nunca dentro de um banco de dados.
- **Web** para navegar, enviar, visualizar, buscar e compartilhar.
- **Apps** para Windows, Linux e Android, que sincronizam as pastas que você
  escolher, nos dois sentidos.
- **Lixeira, versões antigas e cotas** por usuário.
- **Um contêiner só**: a web, a API e o motor de sincronização.

## Como usar

```bash
git clone https://github.com/BrunoAmaral507/file-browser-sync.git
cd file-browser-sync
docker compose up -d
docker compose logs | grep -i password   # senha inicial do usuário admin
```

A interface fica em `http://<servidor>:8880`. A porta `22000` (TCP e UDP) é a da
sincronização do app do computador — opcional: sem ela o app sincroniza pelo
endereço do site.

O `compose.yaml` do repositório já traz tudo configurado (volumes, limites,
segurança). Os dados ficam em pastas comuns em `./data`; a imagem roda como o
usuário de UID 1000.

## Links

- Código, documentação e instaladores dos apps:
  [github.com/BrunoAmaral507/file-browser-sync](https://github.com/BrunoAmaral507/file-browser-sync)
- Versões dos apps: [Releases](https://github.com/BrunoAmaral507/file-browser-sync/releases)

## Etiquetas

- `1.0.12` — versão fixa (recomendada no `compose.yaml`)
- `latest` — a versão mais recente

Imagem para `linux/amd64`. As licenças do File Browser (Apache-2.0) e do
Syncthing (MPL-2.0) vão dentro da imagem, em `/licenses`.
