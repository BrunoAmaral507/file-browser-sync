import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../l10n/l10n.dart';
import '../session/session_provider.dart';

/// O menu de navegação do app — os mesmos quatro lugares da barra lateral
/// da web (`server/frontend/src/components/Sidebar.vue`), na mesma ordem e
/// com as mesmas palavras, mais o espaço usado no rodapé. Antes as telas se
/// alcançavam em cadeia (Sincronização só por Arquivos, Lixeira só por
/// Sincronização) e as opções ficavam num `⋮` à direita.
///
/// Fica aqui, e não no `lv_ui`: mesma convenção do `fbsync_app_bar.dart` —
/// cada app tem a sua árvore de widgets, e o desktop navega por abas, não
/// por gaveta.
class AppDrawer extends ConsumerWidget {
  const AppDrawer({super.key, required this.current});

  /// A rota em que a pessoa está, para marcar o item correspondente.
  final String current;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final session = ref.watch(sessionProvider);
    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            _Header(
              username: session.username ?? '',
              server: session.client?.baseUrl,
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  _NavItem(
                    icon: Icons.folder,
                    label: l10n.navFiles,
                    route: '/arquivos',
                    current: current,
                  ),
                  // Right under Arquivos because they answer the same
                  // question from the two sides: what is here, and what
                  // the server has.
                  _NavItem(
                    icon: Icons.cloud_outlined,
                    label: l10n.navServerFiles,
                    route: '/servidor',
                    current: current,
                  ),
                  _NavItem(
                    icon: Icons.delete_outline,
                    label: l10n.navTrash,
                    route: '/lixeira',
                    current: current,
                  ),
                  _NavItem(
                    icon: Icons.sync,
                    label: l10n.navSync,
                    route: '/sincronizacao',
                    current: current,
                  ),
                  _NavItem(
                    icon: Icons.account_circle,
                    label: l10n.navAccount,
                    route: '/conta',
                    current: current,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            const _SpaceFooter(),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.username, required this.server});

  final String username;
  final String? server;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
      color: colorScheme.surfaceContainerLow,
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: colorScheme.primaryContainer,
            foregroundColor: colorScheme.onPrimaryContainer,
            child: const Icon(Icons.folder_copy_rounded, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  username,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (server != null)
                  Text(
                    displayServer(server!),
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.route,
    required this.current,
  });

  final IconData icon;
  final String label;
  final String route;
  final String current;

  @override
  Widget build(BuildContext context) {
    final selected = current == route;
    final colorScheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(
        icon,
        color: selected ? colorScheme.primary : colorScheme.onSurfaceVariant,
      ),
      title: Text(
        label,
        style: TextStyle(
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          color: selected ? colorScheme.primary : null,
        ),
      ),
      selected: selected,
      selectedTileColor: colorScheme.primaryContainer.withValues(alpha: 0.35),
      onTap: () {
        Navigator.of(context).pop();
        // Destinos de topo: trocam entre si, nunca empilham.
        if (!selected) context.go(route);
      },
    );
  }
}

/// Quanto da cota está em uso, com os mesmos números e as mesmas cores da
/// barra lateral da web — copiado do `_SpaceSection` da aba Conta do
/// desktop. Mais a versão do app, como os créditos da web.
class _SpaceFooter extends ConsumerStatefulWidget {
  const _SpaceFooter();

  @override
  ConsumerState<_SpaceFooter> createState() => _SpaceFooterState();
}

class _SpaceFooterState extends ConsumerState<_SpaceFooter> {
  LvDiskUsage? _usage;
  String? _version;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final client = ref.read(sessionProvider).client;
    try {
      final version = (await PackageInfo.fromPlatform()).version;
      if (mounted) setState(() => _version = version);
    } catch (_) {
      // Só os créditos.
    }
    if (client == null) return;
    try {
      final usage = await SyncApi(client).usage();
      if (mounted) setState(() => _usage = usage);
    } catch (_) {
      // Sem rede: a gaveta continua navegando, só não diz o espaço.
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final u = _usage;
    final ratio = u != null && u.quota && u.total > 0 ? u.used / u.total : 0.0;
    final nearFull = ratio >= 0.9;
    // Como a barra da web: ocre a partir de 90% (enchendo), vermelho só a
    // partir de 97% (prestes a recusar).
    final tone = ratio >= 0.97 ? colorScheme.error : colorScheme.tertiary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (u != null) ...[
            Text(
              diskUsageText(u),
              style: textTheme.bodySmall?.copyWith(
                color: nearFull ? tone : colorScheme.onSurfaceVariant,
                fontWeight: nearFull ? FontWeight.w600 : null,
              ),
            ),
            if (u.quota) ...[
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: ratio.clamp(0.0, 1.0),
                  minHeight: 4,
                  backgroundColor: colorScheme.outlineVariant,
                  color: nearFull ? tone : colorScheme.primary,
                ),
              ),
            ],
            const SizedBox(height: 12),
          ],
          Text(
            _version == null
                ? 'File Browser Sync'
                : 'File Browser Sync $_version',
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// O botão que abre a gaveta — o `≡` no canto superior esquerdo, no lugar
/// onde a web põe o dela (`HeaderBar.vue`). O nome não é `DrawerButton`
/// porque o Material já tem um widget com esse nome, e os dois viriam no
/// mesmo `import 'package:flutter/material.dart'`.
class OpenDrawerButton extends StatelessWidget {
  const OpenDrawerButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    icon: const Icon(Icons.menu),
    tooltip: context.l10n.drawerOpen,
    onPressed: Scaffold.of(context).openDrawer,
  );
}
