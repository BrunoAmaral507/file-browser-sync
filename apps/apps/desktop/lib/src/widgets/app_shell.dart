import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../l10n/l10n.dart';
import '../theme/app_theme.dart';
import 'update_banner.dart';

/// Persistent top navigation bar shared by every top-level screen —
/// inspired by (not a pixel clone of) the real ownCloud Desktop client's
/// top bar. Multiple accounts aren't a concept this app has (single
/// self-hosted server per login), so there's no "Adicionar Conta" button —
/// that same slot is used instead for [primaryAction], a screen-specific
/// quick action (e.g. "Nova pasta" on the Sincronização screen) passed in by
/// the current screen rather than floating disconnected over its content.
///
/// No avatar/username or a separate "Sair" button here — both already live
/// inside the "Conta" tab (AccountScreen), and repeating them in the bar
/// itself was redundant per direct feedback.
class AppShell extends StatelessWidget {
  const AppShell({
    super.key,
    required this.currentIndex,
    required this.child,
    this.primaryAction,
    this.onPrimaryAction,
    this.onRefresh,
  });

  /// 0 = Sincronização, 1 = Outros aparelhos, 2 = Atividade,
  /// 3 = Lixeira, 4 = Conta.
  final int currentIndex;
  final Widget child;
  final Widget? primaryAction;

  /// What Ctrl+N does on this screen (the same thing as [primaryAction]).
  final VoidCallback? onPrimaryAction;

  /// What F5 / Ctrl+R does on this screen.
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // The primary action stays in the bar on every tab — it used to vanish
    // on Atividade/Conta and shift the bar. Elsewhere it goes to
    // Sincronização and opens the dialog there.
    final primaryTap =
        onPrimaryAction ?? () => context.go('/sincronizacao?nova=1');
    final action =
        primaryAction ??
        AppShellAction(
          icon: Icons.add,
          label: context.l10n.shellSyncFolder,
          tooltip: context.l10n.shellSyncFolderTooltip,
          onTap: primaryTap,
        );

    // Desktop keyboard accelerators — the app had none. Ctrl+1/2/3/4 switch
    // tabs everywhere; Ctrl+N and F5/Ctrl+R act on the current screen when
    // it offers that action.
    final shortcuts = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
          context.go('/sincronizacao'),
      const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
          context.go('/atividade'),
      const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
          context.go('/lixeira'),
      const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
          context.go('/conta'),
      const SingleActivator(LogicalKeyboardKey.keyN, control: true): primaryTap,
      if (onRefresh != null) ...{
        const SingleActivator(LogicalKeyboardKey.f5): onRefresh!,
        const SingleActivator(LogicalKeyboardKey.keyR, control: true):
            onRefresh!,
      },
    };

    return CallbackShortcuts(
      bindings: shortcuts,
      child: Focus(
        autofocus: true,
        child: _scaffold(context, colorScheme, action),
      ),
    );
  }

  Widget _scaffold(
    BuildContext context,
    ColorScheme colorScheme,
    Widget action,
  ) {
    return Scaffold(
      body: Column(
        children: [
          // Below ~900 px the labeled items no longer fit: icons only,
          // the name kept in the tooltip and for screen readers.
          LayoutBuilder(
            builder: (context, constraints) => _CompactBar(
              compact: constraints.maxWidth < _compactBelow,
              child: Container(
                color: colorScheme.surfaceContainerLow,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    _NavTab(
                      icon: Icons.sync,
                      label: context.l10n.shellTabSync,
                      shortcut: 'Ctrl+1',
                      selected: currentIndex == 0,
                      onTap: () => context.go('/sincronizacao'),
                    ),
                    // A thin rule sets the action apart from the tabs: still a
                    // bar label, as asked, but no longer read as a fourth tab.
                    const SizedBox(width: 12),
                    Container(
                      width: 1,
                      height: 32,
                      color: colorScheme.outlineVariant,
                    ),
                    const SizedBox(width: 12),
                    action,
                    const Spacer(),
                    // What the account has on other devices is no longer a
                    // tab: it is the second half of the Sincronização list,
                    // which is where someone looks for a folder they cannot
                    // find — and it leaves no empty tab for whoever has a
                    // single computer.
                    _NavTab(
                      icon: Icons.history,
                      label: context.l10n.shellTabActivity,
                      shortcut: 'Ctrl+2',
                      selected: currentIndex == 2,
                      onTap: () => context.go('/atividade'),
                    ),
                    const SizedBox(width: 8),
                    _NavTab(
                      icon: Icons.delete_outline,
                      label: context.l10n.shellTabTrash,
                      shortcut: 'Ctrl+3',
                      selected: currentIndex == 3,
                      onTap: () => context.go('/lixeira'),
                    ),
                    const SizedBox(width: 8),
                    _NavTab(
                      icon: Icons.account_circle,
                      label: context.l10n.shellTabAccount,
                      shortcut: 'Ctrl+4',
                      selected: currentIndex == 4,
                      onTap: () => context.go('/conta'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Divider(height: 1, thickness: 1, color: colorScheme.outlineVariant),
          const UpdateBanner(),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// Bar width under which tabs and the action show only their icon.
const double _compactBelow = 900;

/// Tells the bar's items whether there is room for their labels.
class _CompactBar extends InheritedWidget {
  const _CompactBar({required this.compact, required super.child});

  final bool compact;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CompactBar>()?.compact ??
      false;

  @override
  bool updateShouldNotify(_CompactBar old) => old.compact != compact;
}

/// One icon-over-label tab button. Deliberately the SAME icon glyph whether
/// selected or not (no outlined→filled swap — that changed the icon's shape
/// for no reason a user could see, per direct feedback), no solid pill fill
/// behind the selected one either (a strong colored block right next to
/// plain-colored siblings made the unselected ones read as "missing" by
/// contrast), and — per further direct feedback — no color/weight
/// difference between the two states either: every label uses the same
/// light, neutral tone, and the thin underline below is the ONLY signal for
/// which tab is current.
class _NavTab extends StatelessWidget {
  const _NavTab({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.shortcut,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String shortcut;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Same color and weight whether selected or not — per direct feedback,
    // the underline below is the only thing that should indicate which tab
    // is current, not a color/weight difference too. Full onSurface (not
    // the dimmer onSurfaceVariant), matching the same white/near-white this
    // theme's ordinary body text already uses, per further direct feedback.
    final fg = colorScheme.onSurface;
    final compact = _CompactBar.of(context);
    // A screen reader hears "Sincronização, aba, selecionada": the
    // underline alone said nothing to it.
    return Semantics(
      button: true,
      selected: selected,
      label: compact ? label : null,
      child: Tooltip(
        message: compact ? '$label ($shortcut)' : shortcut,
        waitDuration: const Duration(milliseconds: 600),
        child: Material(
          // Plain text, no button-like background fill — per direct feedback,
          // these are top-bar navigation labels, not buttons.
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            // A faint hover (the default read stronger than the current
            // tab's underline) and a clear keyboard focus.
            hoverColor: colorScheme.onSurface.withValues(alpha: 0.04),
            focusColor: colorScheme.primary.withValues(alpha: 0.18),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              // As wide as the label (a fixed 52 px was narrower than
              // "Sincronização"), 4 px: still the only sign of the current
              // tab, as asked — just easier to see.
              child: IntrinsicWidth(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(icon, color: fg, size: 20),
                    if (!compact) ...[
                      const SizedBox(height: 4),
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(color: fg),
                      ),
                    ],
                    const SizedBox(height: 3),
                    Container(
                      height: 4,
                      constraints: const BoxConstraints(minWidth: 24),
                      decoration: BoxDecoration(
                        color: selected
                            ? colorScheme.primary
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(
                          AppTheme.radiusSmall,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact "+ Nova pasta" quick action, the same left-of-tabs slot ownCloud
/// Desktop's own "Adicionar Conta" button sits in — passed as
/// [AppShell.primaryAction] instead of floating over the content as a
/// FloatingActionButton.
class AppShellAction extends StatelessWidget {
  const AppShellAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.tooltip,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Names the action and its shortcut on hover, and for screen readers.
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Same color as the nav tabs beside it (full onSurface, matching this
    // theme's ordinary body text), not the darker primary color — per
    // direct feedback, a top-bar label, not a button.
    final fg = colorScheme.onSurface;
    final compact = _CompactBar.of(context);
    return Semantics(
      button: true,
      label: compact ? label : null,
      child: Tooltip(
        message: tooltip ?? label,
        waitDuration: const Duration(milliseconds: 600),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            // A faint hover (the default read stronger than the current
            // tab's underline) and a clear keyboard focus.
            hoverColor: colorScheme.onSurface.withValues(alpha: 0.04),
            focusColor: colorScheme.primary.withValues(alpha: 0.18),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // The glyph in the brand colour: what tells this action
                  // apart from the tabs beside it, while the label stays a
                  // plain top-bar label (as asked — not a button).
                  Icon(icon, color: colorScheme.primary, size: 22),
                  if (!compact) ...[
                    const SizedBox(height: 2),
                    Text(
                      label,
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(color: fg),
                    ),
                  ],
                  // The tabs' underline slot (4 + 3), so this label sits on
                  // the same line as theirs instead of a few pixels lower.
                  const SizedBox(height: 7),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
