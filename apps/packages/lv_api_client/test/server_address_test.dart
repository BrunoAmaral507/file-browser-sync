import 'package:lv_api_client/lv_api_client.dart';
import 'package:test/test.dart';

void main() {
  test('local: this network and this machine', () {
    for (final h in [
      'localhost',
      'nas',
      'nuvem.local',
      'casa.lan',
      'x.home.arpa',
      '127.0.0.1',
      '10.0.2.2',
      '172.16.0.5',
      '172.31.255.1',
      '192.168.10.20',
      '100.101.1.2',
      '169.254.3.4',
      '[::1]',
      'fd12::1',
      'fe80::1',
    ]) {
      expect(isLocalHost(h), isTrue, reason: h);
    }
  });

  test('not local: the internet', () {
    for (final h in [
      'nuvem.minhacasa.com',
      '8.8.8.8',
      '172.32.0.1',
      '192.169.0.1',
      '100.128.0.1',
      '2001:db8::1',
      '',
    ]) {
      expect(isLocalHost(h), isFalse, reason: h);
    }
  });

  test('warns only for typed http to a server outside the network', () {
    expect(isPlainHttpOverInternet('http://nuvem.minhacasa.com'), isTrue);
    expect(isPlainHttpOverInternet(' HTTP://1.2.3.4:8080/ '), isTrue);
    expect(isPlainHttpOverInternet('https://nuvem.minhacasa.com'), isFalse);
    expect(isPlainHttpOverInternet('http://192.168.10.20:8880'), isFalse);
    expect(isPlainHttpOverInternet('nuvem.minhacasa.com'), isFalse);
  });

  test('host of an address typed without a scheme', () {
    expect(hostOfTyped('nuvem.minhacasa.com:8443/x'), 'nuvem.minhacasa.com');
    expect(hostOfTyped(' 192.168.10.20:8880 '), '192.168.10.20');
  });
}
