import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n/l10n.dart';
import '../session/session_provider.dart';

/// "zzdono compartilhou “Viagem 2026” com você": what someone shared shows
/// up in Arquivos do servidor like any other folder, with nothing saying it
/// is new. The web and the desktop have said so since 2026-10-24; this is
/// the phone's turn, with the rule shared ([NewShareCheck]) and the looking
/// done the way UpdateBanner does it — when this screen opens, not on a
/// timer. Said once: the first look only records what is already there.
class ShareBanner extends ConsumerStatefulWidget {
  const ShareBanner({super.key});

  @override
  ConsumerState<ShareBanner> createState() => _ShareBannerState();
}

class _ShareBannerState extends ConsumerState<ShareBanner> {
  List<FileEntry> _fresh = const [];

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final session = ref.read(sessionProvider);
    final client = session.client;
    if (client == null) return;
    try {
      final dir = await getApplicationSupportDirectory();
      final fresh = await NewShareCheck(
        listRoot: () => FilesApi(client).get('/'),
        // Per server and per user: the same name on another server is
        // someone else, and their shares are not this person's old news.
        store: File(
          '${dir.path}/shared-seen-${Uri.parse(client.baseUrl).host}'
          '-${session.username ?? 'usuario'}.json',
        ),
      ).check();
      if (mounted) setState(() => _fresh = fresh);
    } catch (_) {
      // Only a notice.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_fresh.isEmpty) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    final one = _fresh.length == 1 ? _fresh.first : null;
    return Container(
      width: double.infinity,
      color: colorScheme.secondaryContainer,
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          Icon(Icons.folder_shared, color: colorScheme.onSecondaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              one != null
                  ? context.l10n.shareOneBody('${one.sharedBy}', one.name)
                  : context.l10n.shareManyBody(_fresh.length),
              style: TextStyle(color: colorScheme.onSecondaryContainer),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.onSecondaryContainer,
              foregroundColor: colorScheme.secondaryContainer,
            ),
            // Where it actually is: shared items sit in the server's listing
            // of this person's files, not among the folders of this phone.
            onPressed: () {
              setState(() => _fresh = const []);
              context.go('/servidor');
            },
            child: Text(context.l10n.shareOpen),
          ),
        ],
      ),
    );
  }
}
