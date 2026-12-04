import 'package:lv_api_client/lv_api_client.dart';
import 'package:test/test.dart';

LvInstaller _i(String name, String kind) =>
    LvInstaller(name: name, platform: 'linux', kind: kind, size: 1);

void main() {
  test('compareVersions compares numbers, not text', () {
    expect(compareVersions('0.2.0', '0.1.9'), greaterThan(0));
    expect(compareVersions('0.1.10', '0.1.9'), greaterThan(0));
    expect(compareVersions('1.0.0', '1.0.0+5'), 0);
    expect(compareVersions('0.1.0', '0.2.0'), lessThan(0));
  });

  test('newerInstaller picks the newest of the right kind only', () {
    final list = [
      _i('file-browser-sync_0.2.0_amd64.deb', 'deb'),
      _i('File-Browser-Sync-0.3.0-x86_64.AppImage', 'appimage'),
      _i('file-browser-sync-0.1.0.apk', 'apk'),
      _i('sem-versao.deb', 'deb'),
      // The Windows name is the odd one: capitals and "-setup" after the
      // version, and it is the only kind whose updater runs an installer.
      _i('File-Browser-Sync-0.3.10-setup.exe', 'exe'),
    ];
    expect(
      newerInstaller(list, kind: 'deb', current: '0.1.0')?.name,
      'file-browser-sync_0.2.0_amd64.deb',
    );
    expect(newerInstaller(list, kind: 'deb', current: '0.2.0'), isNull);
    expect(newerInstaller(list, kind: 'apk', current: '0.1.0'), isNull);
    expect(
      newerInstaller(list, kind: 'appimage', current: '0.2.0')?.version,
      '0.3.0',
    );
    // 0.3.10 is newer than 0.3.9: the number, not the text.
    expect(
      newerInstaller(list, kind: 'exe', current: '0.3.9')?.name,
      'File-Browser-Sync-0.3.10-setup.exe',
    );
    expect(newerInstaller(list, kind: 'exe', current: '0.3.10'), isNull);
  });
}
