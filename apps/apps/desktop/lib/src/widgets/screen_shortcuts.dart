import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// F5 / Ctrl+R refresh and Esc back, for the screens opened from a folder
/// (Conflitos, Versões, Erros) — they sit outside AppShell's shortcuts.
class ScreenShortcuts extends StatelessWidget {
  const ScreenShortcuts({super.key, required this.child, this.onRefresh});

  final Widget child;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        if (onRefresh != null) ...{
          const SingleActivator(LogicalKeyboardKey.f5): onRefresh!,
          const SingleActivator(LogicalKeyboardKey.keyR, control: true):
              onRefresh!,
        },
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(autofocus: true, child: child),
    );
  }
}
