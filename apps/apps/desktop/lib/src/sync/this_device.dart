import 'package:lv_api_client/lv_api_client.dart';

/// Which paired device in [devices] is the computer the app is running on —
/// the one row that gets the "(este computador)" label — or null when it
/// cannot be told apart.
///
/// The server never sends the real Device ID back (sync_handlers.go's
/// redactDevice), so the app cannot recognise itself by identity. Two
/// handles are left, in this order:
///
///  * [pairedLinkId]: the opaque DeviceLink id the server returned when
///    this install paired, kept next to the pairing marker. Exact, and the
///    only one that survives two installs sharing a hostname.
///  * the hostname, for an install that paired before the id was kept.
///    Used only when exactly one device carries it: when two do, saying
///    "this computer" about both is worse than saying it about neither —
///    which is what the rename of the application id produced here, a
///    second pairing under a new Syncthing identity and the same hostname.
String? thisDeviceLinkId(
  List<LvDeviceLink> devices, {
  String? pairedLinkId,
  required String hostname,
}) {
  if (pairedLinkId != null && pairedLinkId.isNotEmpty) {
    for (final d in devices) {
      if (d.id == pairedLinkId) return d.id;
    }
    // Paired, but that link is gone (revoked on the server): fall through
    // rather than claim a different row.
  }
  if (hostname.isEmpty) return null;
  String? match;
  for (final d in devices) {
    if (d.name != hostname) continue;
    if (match != null) return null; // more than one: ambiguous
    match = d.id;
  }
  return match;
}
