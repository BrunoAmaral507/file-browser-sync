import 'package:flutter/material.dart';

import '../l10n/l10n.dart';

/// Top bar — the same as the desktop's (`apps/desktop/lib/src/widgets/
/// fbsync_app_bar.dart`) and the web header: a low surface with a hairline
/// below, the title and an optional second line (where you are). It used to
/// be a solid brand-blue block with a cloud glyph, the one place the
/// Android app looked like another product. Duplicated rather than shared
/// through lv_ui: each app has its own widget tree and this is small.
class FbSyncAppBar extends StatelessWidget implements PreferredSizeWidget {
  const FbSyncAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.actions,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget>? actions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight + 9);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return AppBar(
      leading: leading,
      toolbarHeight: kToolbarHeight + 8,
      backgroundColor: colorScheme.surfaceContainerLow,
      foregroundColor: colorScheme.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: leading == null ? 16 : 4,
      title: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            overflow: TextOverflow.ellipsis,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (subtitle != null)
            Text(
              subtitle!,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
      actions: [...?actions, const SizedBox(width: 4)],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Divider(
          height: 1,
          thickness: 1,
          color: colorScheme.outlineVariant,
        ),
      ),
    );
  }
}

/// The app bar's back button, labelled for TalkBack.
class BackToButton extends StatelessWidget {
  const BackToButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    icon: const Icon(Icons.arrow_back),
    tooltip: context.l10n.commonBack,
    onPressed: onPressed,
  );
}
