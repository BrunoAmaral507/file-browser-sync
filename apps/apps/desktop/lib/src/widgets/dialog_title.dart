import 'package:flutter/material.dart';

/// Icon + text title for an [AlertDialog] — every confirmation dialog in
/// this app used to be a bare `Text(...)` title, indistinguishable from any
/// other generic Material dialog. [color] defaults to the theme's warning
/// tone (tertiary) since most of this app's dialogs confirm a destructive or
/// irreversible action; pass [Theme.of(context).colorScheme.primary] for a
/// neutral one like "criar pasta".
class DialogIconTitle extends StatelessWidget {
  const DialogIconTitle({
    super.key,
    required this.icon,
    required this.text,
    this.color,
  });

  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: color ?? Theme.of(context).colorScheme.tertiary),
        const SizedBox(width: 12),
        Expanded(child: Text(text)),
      ],
    );
  }
}
