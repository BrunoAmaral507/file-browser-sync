import 'dart:async';

import 'package:http/http.dart' show ClientException;
import 'package:lv_api_client/lv_api_client.dart';
import 'package:test/test.dart';

void main() {
  test('HTTP failures read as plain pt-BR, never as codes', () {
    expect(
      friendlyErrorMessage(LvApiException(401, 'x')),
      contains('sessão expirou'),
    );
    expect(
      friendlyErrorMessage(LvApiException(404, 'x')),
      contains('Não encontrado'),
    );
    expect(
      friendlyErrorMessage(LvApiException(507, 'x')),
      contains('Sem espaço'),
    );
    // The server's own disk: neutral, and never "your quota".
    final diskFull = friendlyErrorMessage(
      LvApiException(
        507,
        '507 Insufficient Storage (server storage unavailable)',
      ),
    );
    expect(diskFull, contains('problema no servidor'));
    expect(diskFull, isNot(contains('Sem espaço')));
    expect(diskFull, isNot(contains('disco')));
    expect(
      friendlySyncError('server storage unavailable'),
      allOf(
        contains('servidor não conseguiu gravar'),
        isNot(contains('disco')),
      ),
    );
    expect(
      friendlySyncError('write x: no space left on device'),
      contains('deste computador'),
    );
    expect(
      friendlySyncError(
        r'insufficient space on disk for database (C:\st\index-v2): '
        'current 0.91 % < required 1 %',
      ),
      contains('disco do sistema'),
    );
    expect(
      friendlyErrorMessage(LvApiException(503, 'x')),
      contains('servidor teve um problema'),
    );
    for (final code in [400, 401, 403, 404, 409, 413, 429, 500, 507]) {
      final text = friendlyErrorMessage(LvApiException(code, 'raw'));
      expect(text, isNot(contains('$code')));
      expect(text, isNot(contains('LvApiException')));
    }
  });

  test('413 is never blamed on the quota; 409 says when it is sync', () {
    expect(
      friendlyErrorMessage(LvApiException(413, 'x')),
      isNot(contains('cota')),
    );
    expect(
      friendlyErrorMessage(
        LvApiException(409, '409 Conflict (folder already synced)'),
      ),
      contains('já é sincronizada'),
    );
  });

  test('network failures and anything else', () {
    expect(
      friendlyErrorMessage(ClientException('SocketException: refused')),
      contains('Sem conexão com o servidor'),
    );
    expect(
      friendlyErrorMessage(TimeoutException('t')),
      contains('Sem conexão com o servidor'),
    );
    expect(
      friendlyErrorMessage(StateError('Syncthing x')),
      'Algo deu errado. Tente de novo.',
    );
  });
}
