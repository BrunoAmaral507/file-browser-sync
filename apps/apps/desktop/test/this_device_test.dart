import 'package:flutter_test/flutter_test.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:fbsync_desktop/src/sync/this_device.dart';

LvDeviceLink _device(String id, String name) => LvDeviceLink(
  id: id,
  ownerUserId: 1,
  name: name,
  platform: 'linux',
  pairedAt: DateTime(2026, 10, 26),
);

void main() {
  test('the kept link id wins, even against a same-named device', () {
    final devices = [
      _device('velho', 'debian-bruno'),
      _device('novo', 'debian-bruno'),
    ];
    expect(
      thisDeviceLinkId(devices, pairedLinkId: 'novo', hostname: 'debian-bruno'),
      'novo',
    );
  });

  test('two devices share the hostname and no id was kept: nobody is us', () {
    // What the application id rename produced: the computer paired again
    // under a new Syncthing identity, so two rows carry the same hostname.
    // Labelling both "(este computador)" is what sent the user looking.
    final devices = [
      _device('velho', 'debian-bruno'),
      _device('novo', 'debian-bruno'),
    ];
    expect(
      thisDeviceLinkId(devices, pairedLinkId: null, hostname: 'debian-bruno'),
      isNull,
    );
  });

  test('a single device with this hostname is us, with no id kept', () {
    final devices = [_device('a', 'debian-bruno'), _device('b', 'notebook')];
    expect(
      thisDeviceLinkId(devices, pairedLinkId: null, hostname: 'debian-bruno'),
      'a',
    );
  });

  test('a revoked link falls back to the hostname instead of guessing', () {
    final devices = [_device('a', 'debian-bruno')];
    expect(
      thisDeviceLinkId(
        devices,
        pairedLinkId: 'sumiu',
        hostname: 'debian-bruno',
      ),
      'a',
    );
  });

  test('no device carries this hostname: nobody is us', () {
    expect(
      thisDeviceLinkId([_device('a', 'notebook')], hostname: 'debian-bruno'),
      isNull,
    );
  });
}
