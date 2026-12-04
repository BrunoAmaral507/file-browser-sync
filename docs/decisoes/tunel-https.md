# Sincronizar pelo mesmo HTTPS da web

**Contexto**: a web e o Android só usam o domínio; o app do computador precisava de uma porta à
parte no roteador, porque o protocolo do Syncthing não é HTTP e o Cloudflare/proxy não o carrega.

**Decisão** (2026-12-01): `GET /api/sync/tunnel` (WebSocket, quadros binários = os bytes crus) liga
um aparelho logado ao Syncthing do próprio servidor, e só a ele. No app, `SyncTunnel` escuta em
127.0.0.1 e cada conexão vira um WebSocket; o Syncthing vê um endereço comum. **Sem patch**: o TLS
dele segue por dentro, então o proxy não lê os arquivos e o aparelho continua precisando de
pareamento.

**Quem escolhe o caminho é o app** (`SyncRoute`), não o Syncthing: 127.0.0.1 conta como rede local
para ele, e ele preferiria o túnel ao endereço direto. Direto enquanto responde; duas conferências
(10 s cada) sem conexão → túnel; de volta ao direto quando ele responde, com tentativas cada vez
mais espaçadas (um endereço privado pode ser de outra máquina noutra rede). O servidor anuncia
`tunnel: true` em `/api/sync/server-device`; contra um servidor antigo nada muda.

**Para usar sem porta no roteador**: `FB_SYNC_ADDRESS=<IP do servidor na rede local>:<porta>`. Em
casa vai direto; fora, pelo túnel.

**Medido** (Syncthing e servidor reais, 200 MB, máquina local): 43 MB/s direto, 35 pelo túnel, 34
pelo túnel com 40 ms de ida e volta, igual atrás de um nginx. Três quedas no meio do envio: termina
e todos os arquivos conferem. 150 s parado num proxy que corta aos 45 s de silêncio: nenhum corte
(ping a cada 30 s nos dois lados). Porta direta derrubada: no túnel em ~20 s. Não medido: a
Cloudflare de verdade.

**Detalhes que importam**
- `reconnectionIntervalS` 5 no app (era 20): três quedas seguidas, 24 s em vez de 39 (médias).
  Por isso o `SyncTunnel` recua 5–30 s quando o servidor recusa: sessão vencida viraria um 401 no
  log a cada 5 s.
- `WebSocket.close()` lança se um `addStream` está em curso: fechar sempre o socket local antes.
- Limite de 32 túneis por conta (`tunnelsPerUser`).

**Cloudflare** (lido em 2026-12-01): WebSocket em todos os planos, conexões podem cair em deploys
deles; corpo de pedido limitado a 100 MB no plano grátis (**atinge o Android**, que envia o arquivo
num POST só — a web usa tus em blocos de 10 MB); os termos da CDN permitem limitar quem serve vídeo
ou proporção grande de arquivos grandes.

**Descartado**: motor HTTP próprio no computador (perde o envio por blocos e os arquivos sob
demanda); dividir a 443 por ALPN no proxy (não passa pelo Cloudflare).

## Publicado (2026-12-01)

Pelo Cloudflare Tunnel + NPM reais, sem endereço direto: 100 MB subiram a 4,8 MB/s, 10 arquivos
idênticos nos dois lados, 0 perdas de conexão em 4 min parado. `FB_SYNC_ADDRESS` passou a ser o
endereço da rede local (direto em casa, túnel fora) e a porta do roteador pode ser fechada.

Para sair do Cloudflare sem mexer nos apps: apontar o domínio direto (DNS-only) para a 443 do
roteador → NPM, com certificado válido no NPM. Ou devolver o `FB_SYNC_ADDRESS` público e abrir a
porta de sync. Termos: a restrição a vídeo/arquivo grande é escrita para o CDN e não cita Tunnel;
se vale para Tunnel não está dito.

**Tudo pelo domínio, mesmo em casa** (2026-12-01, a pedido do usuário, para testar o caminho real):
`FB_SYNC_ADDRESS` comentado no servidor. Sem ele o app tenta o domínio na porta de sync, o Cloudflare
não atende e ele usa o túnel. Vale quando o app reabre. Para voltar ao direto em casa, descomentar.
