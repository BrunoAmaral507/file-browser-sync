import 'dart:io';

/// Whether [host] is on this network (or this machine): a name that only
/// resolves here, or a private / loopback / link-local address. Plain http
/// is only ever chosen on its own for these — anywhere else someone between
/// the app and the server could force the downgrade and read the password.
bool isLocalHost(String host) {
  var h = host.toLowerCase();
  if (h.startsWith('[') && h.endsWith(']')) h = h.substring(1, h.length - 1);
  if (h.isEmpty) return false;
  final ip = InternetAddress.tryParse(h);
  if (ip == null) {
    return !h.contains('.') ||
        const [
          '.local',
          '.lan',
          '.home',
          '.internal',
          '.home.arpa',
          '.localhost',
        ].any(h.endsWith);
  }
  if (ip.isLoopback || ip.isLinkLocal) return true;
  final b = ip.rawAddress;
  if (ip.type == InternetAddressType.IPv4) {
    return b[0] == 10 ||
        (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
        (b[0] == 192 && b[1] == 168) ||
        // Carrier-grade NAT range, which is also what Tailscale hands out.
        (b[0] == 100 && b[1] >= 64 && b[1] <= 127);
  }
  return (b[0] & 0xfe) == 0xfc; // IPv6 unique local, fc00::/7
}

/// The typed address asks for plain http to a server outside this network:
/// the password would cross the internet unencrypted. The login screens warn.
bool isPlainHttpOverInternet(String typed) {
  final t = typed.trim().toLowerCase();
  if (!t.startsWith('http://')) return false;
  final host = Uri.tryParse(t)?.host ?? '';
  return host.isNotEmpty && !isLocalHost(host);
}

/// The host part of an address typed without a scheme ("nuvem.casa:8080").
String hostOfTyped(String typed) =>
    Uri.tryParse('http://${typed.trim()}')?.host ?? '';
