import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../theme/app_theme.dart';

/// Rounded surface the main content of every in-app screen sits inside,
/// floating with a margin over the scaffold's own (slightly different)
/// background — the same layered-surface idea the login screen's card
/// establishes over its gradient background, just subtler here since this
/// is the everyday working view, not a one-off welcome screen.
class ContentPanel extends StatelessWidget {
  const ContentPanel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
        ),
        // This Container's own background sits between any descendant
        // ListTile/InkWell and the Scaffold's distant root Material, which
        // hides their ink splashes (Flutter throws "ListTile background
        // color or ink splashes may be invisible" for exactly this shape).
        // A transparent Material here gives them a paint surface of their
        // own, right where they are, with no visual change of its own.
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
  }
}

/// Centered icon + message for empty/error states — every screen used to
/// just drop a bare `Text` in the middle of the panel, which read as
/// unfinished rather than "nothing to show yet".
class PanelMessage extends StatelessWidget {
  const PanelMessage({
    super.key,
    required this.icon,
    required this.message,
    this.action,
    this.details,
  });

  final IconData icon;
  final String message;
  final Widget? action;

  /// The raw technical text behind an error (an exception's toString()),
  /// shown only on request — [message] is what the user reads.
  final String? details;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: colorScheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
            if (action != null) ...[const SizedBox(height: 16), action!],
            if (details != null) ...[
              const SizedBox(height: 8),
              _Details(text: details!),
            ],
          ],
        ),
      ),
    );
  }
}

class _Details extends StatefulWidget {
  const _Details({required this.text});

  final String text;

  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton(
          onPressed: () => setState(() => _open = !_open),
          child: Text(
            _open
                ? context.l10n.panelHideDetails
                : context.l10n.panelShowDetails,
          ),
        ),
        if (_open)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SelectableText(
              widget.text,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}
