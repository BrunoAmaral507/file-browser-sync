import 'dart:async' show TimeoutException;
import 'dart:io' show FileSystemException, IOException;

import 'package:http/http.dart' show ClientException;

import 'copy_language.dart';
import 'exceptions.dart';

String _t(String pt, String en) => LvCopyLanguage.pick(pt, en);

/// Whether [error] says nothing about the request itself, only that it did
/// not get through: no network, or a proxy in front with the server away.
/// Worth trying again later, unlike a refusal.
bool isConnectionError(Object error) =>
    error is ClientException ||
    error is TimeoutException ||
    error is IOException && error is! FileSystemException ||
    error is LvApiException &&
        (const {408, 502, 503, 504}.contains(error.statusCode) ||
            error.statusCode >= 520 && error.statusCode <= 530);

/// What the user reads when an action fails — pt-BR (or English, per
/// [LvCopyLanguage]), no exception class
/// names, no HTTP codes, no engine vocabulary. Screens used to show
/// `'Erro: $e'`, which printed things like "LvApiException(500): …" or
/// "Bad state: …" right where the user most needs clarity. The raw text
/// is still worth keeping for whoever diagnoses it: pair this with
/// `error.toString()` behind a "Detalhes" disclosure, never instead of it.
///
/// [fallback] is said for anything that is neither an HTTP nor a network
/// failure (a local problem), where the caller knows the context better.
String friendlyErrorMessage(Object error, {String? fallback}) {
  if (error is LvApiException) {
    final code = error.statusCode;
    if (code == 401) {
      return _t(
        'Sua sessão expirou. Saia da conta e entre de novo.',
        'Your session has expired. Sign out and sign in again.',
      );
    }
    if (code == 403) {
      return _t(
        'Você não tem permissão para fazer isso.',
        'You don\'t have permission to do that.',
      );
    }
    if (code == 404) {
      return _t(
        'Não encontrado no servidor. Pode ter sido removido em outro '
            'lugar; atualize a tela.',
        'Not found on the server. It may have been removed elsewhere; '
            'refresh the screen.',
      );
    }
    if (code == 409 && error.message.contains('folder already synced')) {
      return _t(
        'Esta pasta do servidor já é sincronizada, ou fica dentro (ou em '
            'volta) de uma que já é — pode ser por outra conta. Escolha outra.',
        'This server folder is already synced, or sits inside (or around) '
            'one that is — possibly by another account. Choose another one.',
      );
    }
    if (code == 409 && error.message.contains('(synced folder)')) {
      return _t(
        'Esta pasta é sincronizada, ou tem uma pasta sincronizada dentro. '
            'Para mover ou renomear, remova antes a sincronização.',
        'This folder is synced, or holds one that is. To move or rename it, '
            'stop syncing it first.',
      );
    }
    if (code == 409) {
      return _t(
        'Já existe algo com esse nome ou caminho.',
        'Something with that name or path already exists.',
      );
    }
    // The server's own disk (http/data.go), not the person's quota.
    if (code == 507 && error.message.contains('server storage unavailable')) {
      return _t(
        'Não foi possível salvar agora por um problema no servidor. Não '
            'tem a ver com a sua cota — tente de novo mais tarde e, se '
            'continuar, avise o administrador.',
        'Couldn\'t save right now because of a problem on the server. It has '
            'nothing to do with your quota — try again later and, if it keeps '
            'happening, let the administrator know.',
      );
    }
    // Never the quota (that is 507): something between here and the server
    // limits the size of one request.
    if (code == 413) {
      return _t(
        'O arquivo é grande demais para o caminho até o servidor. Avise o '
            'administrador.',
        'The file is too big for the path to the server. Let the '
            'administrator know.',
      );
    }
    if (code == 507) {
      return _t(
        'Sem espaço na sua cota. Apague arquivos e esvazie a lixeira, ou '
            'peça mais espaço ao administrador.',
        'No space left in your quota. Delete files and empty the trash, or '
            'ask the administrator for more space.',
      );
    }
    if (code == 429) {
      return _t(
        'Muitas tentativas seguidas. Espere um pouco e tente de novo.',
        'Too many attempts in a row. Wait a moment and try again.',
      );
    }
    if (code >= 500) {
      return _t(
        'O servidor teve um problema. Tente de novo em instantes.',
        'The server had a problem. Try again in a moment.',
      );
    }
    return _t(
      'O servidor recusou o pedido.',
      'The server refused the request.',
    );
  }
  if (error is ClientException || error is TimeoutException) {
    // Starts with "Sem conexão": callers prefix their own "Não foi possível
    // carregar…", and two "Não foi possível" in a row read clumsy.
    return _t(
      'Sem conexão com o servidor. Confira a rede e tente de novo.',
      'No connection to the server. Check the network and try again.',
    );
  }
  return fallback ??
      _t('Algo deu errado. Tente de novo.', 'Something went wrong. Try again.');
}
