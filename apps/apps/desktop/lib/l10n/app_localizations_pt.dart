// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Portuguese (`pt`).
class AppLocalizationsPt extends AppLocalizations {
  AppLocalizationsPt([String locale = 'pt']) : super(locale);

  @override
  String get trayOpen => 'Abrir File Browser Sync';

  @override
  String get trayChecking => 'Verificando…';

  @override
  String get trayPauseAll => 'Pausar toda a sincronização';

  @override
  String get trayResumeAll => 'Retomar toda a sincronização';

  @override
  String get trayQuit => 'Fechar o app (a sincronização para)';

  @override
  String trayTooltipStatus(Object headline) {
    return 'File Browser Sync — $headline';
  }

  @override
  String get closeAskTitle => 'Continuar sincronizando?';

  @override
  String get closeAskBody =>
      'O File Browser Sync pode continuar sincronizando sem a janela aberta. Para vê-lo de novo, abra o app pelo menu de aplicativos.';

  @override
  String get closeAskRemember => 'Não perguntar de novo';

  @override
  String get closeAskRememberHint => 'Dá para mudar em Conta → Preferências.';

  @override
  String get notifBackgroundTitle =>
      'O File Browser Sync continua sincronizando';

  @override
  String get notifBackgroundBody =>
      'A janela foi fechada, mas seus arquivos seguem sincronizando. Para parar de vez, use \"Fechar o app\" na aba Conta (ou no ícone da bandeja).';

  @override
  String notifProblemTitle(Object headline) {
    return 'File Browser Sync: $headline';
  }

  @override
  String get notifProblemBody => 'Abra o app para ver o que aconteceu.';

  @override
  String get notifSyncErrorTitle => 'Erro de sincronização';

  @override
  String get notifSyncErrorFolder => 'Pasta';

  @override
  String get notifSyncErrorSomeFolder => 'uma pasta';

  @override
  String notifSyncErrorMany(Object count, Object folder) {
    return '$count erros de sincronização em $folder';
  }

  @override
  String get placeholderSignInTitle => 'Não foi possível baixar';

  @override
  String get placeholderSignInBody =>
      'Entre no File Browser Sync (abra o app) para baixar arquivos que estão só no servidor.';

  @override
  String placeholderDownloadingTitle(Object name) {
    return 'Baixando $name';
  }

  @override
  String placeholderDownloadingBody(Object size) {
    return '$size — abre sozinho quando terminar.';
  }

  @override
  String placeholderNotVirtualTitle(Object name) {
    return 'Não foi possível abrir \"$name\"';
  }

  @override
  String get placeholderNotVirtualBody =>
      'Ele não está numa pasta com arquivos virtuais neste computador.';

  @override
  String placeholderFailedTitle(Object name) {
    return 'Não foi possível baixar \"$name\"';
  }

  @override
  String placeholderFailedBody(Object error) {
    return 'Confira a conexão com o servidor e tente de novo. $error';
  }

  @override
  String get onDemandFolderNotHere => 'pasta não está neste computador';

  @override
  String onDemandGoneFromServer(Object name) {
    return '\"$name\" não está mais no servidor';
  }

  @override
  String get onDemandTimeout => 'download demorou demais';

  @override
  String get shareOneTitle => 'Compartilhado com você';

  @override
  String shareOneBody(Object owner, Object name) {
    return '$owner compartilhou “$name” com você. Sincronize para ter neste computador.';
  }

  @override
  String get shareManyTitle => 'Compartilhados com você';

  @override
  String shareManyBody(Object count) {
    return '$count itens novos foram compartilhados com você. Sincronize os que quiser ter neste computador.';
  }

  @override
  String get shareViewOnWeb => 'Ver na web';

  @override
  String get shareSync => 'Sincronizar';

  @override
  String get trashQuotaTitle => 'Cota quase cheia';

  @override
  String trashQuotaBody(int files, String size, String used, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      files,
      locale: localeName,
      other: '$files arquivos apagados neste computador ($size) foram',
      one: '1 arquivo apagado neste computador ($size) foi',
      zero: '$files arquivos apagados neste computador ($size) foram',
    );
    return '$_temp0 para a Lixeira, que continua ocupando sua cota (usa $used de $total). Esvazie a Lixeira para liberar espaço.';
  }

  @override
  String get trashQuotaOpen => 'Abrir Lixeira';

  @override
  String get updateNotifTitle => 'Nova versão do File Browser Sync';

  @override
  String updateNotifBody(Object version) {
    return 'A versão $version está disponível.';
  }

  @override
  String get updateNotifAction => 'Atualizar';

  @override
  String get updateDebOpened =>
      'O instalador do sistema abriu com o pacote (salvo em ~/Downloads). Depois de instalar, feche e abra o app.';

  @override
  String updateDebCancelled(Object name) {
    return 'A instalação foi cancelada ou não deu certo. O pacote ficou em ~/Downloads/$name.';
  }

  @override
  String updateDownloadFailed(Object error) {
    return 'Não foi possível baixar. $error';
  }

  @override
  String get eventOnThisDevice => 'neste computador';

  @override
  String get eventOnServer => 'no servidor';

  @override
  String eventItemFailed(Object item, Object where, Object error) {
    return 'Falha ao sincronizar $item $where: $error';
  }

  @override
  String eventDeleted(Object where) {
    return 'Apagado $where';
  }

  @override
  String get eventReceivedHere => 'Recebido neste computador';

  @override
  String get eventUpdatedOnServer => 'Atualizado no servidor';

  @override
  String get eventSyncDone => 'Sincronização concluída';

  @override
  String eventFolderError(Object item, Object where, Object error) {
    return 'Erro ao sincronizar $item $where: $error';
  }

  @override
  String transferSending(Object done, Object total) {
    return 'Enviando $done de $total';
  }

  @override
  String transferReceiving(Object done, Object total) {
    return 'Recebendo $done de $total';
  }

  @override
  String transferFilesLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'faltam $count arquivos',
      one: 'falta 1 arquivo',
      zero: 'faltam $count arquivos',
    );
    return '$_temp0';
  }

  @override
  String syncBinaryMissing(Object binary, Object script) {
    return 'o componente de sincronização (data/$binary) não está junto do app — reinstale o app. Em desenvolvimento: rode $script ou defina FBSYNC_SYNCTHING_BINARY.';
  }

  @override
  String get syncServerNoDeviceId =>
      'servidor não reportou seu Device ID de sincronização';

  @override
  String get appTitle => 'File Browser Sync';

  @override
  String get commonCancel => 'Cancelar';

  @override
  String get commonClose => 'Fechar';

  @override
  String get commonTryAgain => 'Tentar de novo';

  @override
  String get commonLoading => 'Carregando…';

  @override
  String get prefsTitle => 'Preferências';

  @override
  String get prefsStartOnLogin => 'Iniciar com o sistema';

  @override
  String get prefsNotifyOnSyncError =>
      'Notificar quando a sincronização falhar';

  @override
  String get prefsCloseWindow => 'Ao fechar a janela';

  @override
  String get prefsCloseAsk => 'Perguntar';

  @override
  String get prefsCloseBackground => 'Continuar em segundo plano';

  @override
  String get prefsCloseQuit => 'Fechar o app';

  @override
  String get prefsTheme => 'Tema';

  @override
  String get prefsThemeSystem => 'Automático';

  @override
  String get prefsThemeLight => 'Claro';

  @override
  String get prefsThemeDark => 'Escuro';

  @override
  String get prefsLanguage => 'Idioma';

  @override
  String get prefsLanguageSystem => 'Automático';

  @override
  String get prefsLanguagePt => 'Português';

  @override
  String get prefsLanguageEn => 'English';

  @override
  String get historyCannotOpenFileManager =>
      'Não foi possível abrir o gerenciador de arquivos.';

  @override
  String get historyOpenFolder => 'Abrir a pasta';

  @override
  String get historyShowInFolder => 'Mostrar na pasta';

  @override
  String get historyRefreshTooltip => 'Atualizar (F5)';

  @override
  String get syncErrorsTitle => 'Erros de sincronização';

  @override
  String syncErrorsLoadFailed(String reason) {
    return 'Não foi possível carregar os erros desta pasta. $reason';
  }

  @override
  String get syncErrorsEmpty => 'Nenhum erro de sincronização nesta pasta.';

  @override
  String get syncErrorsWholeFolder => 'A pasta inteira';

  @override
  String syncErrorsOnThisComputer(String reason) {
    return 'Neste computador: $reason';
  }

  @override
  String syncErrorsOnServer(String reason) {
    return 'No servidor: $reason';
  }

  @override
  String historyRestored(String name) {
    return '\"$name\" restaurado.';
  }

  @override
  String get historyRestore => 'Restaurar';

  @override
  String historySetByAdmin(String rule) {
    return '$rule Definido pelo administrador.';
  }

  @override
  String historyVersionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count versões',
      one: '1 versão',
      zero: '$count versões',
    );
    return '$_temp0';
  }

  @override
  String get trashTitle => 'Lixeira';

  @override
  String get trashPurgeTitle => 'Excluir definitivamente?';

  @override
  String trashPurgeMessage(String name) {
    return '\"$name\" e todas as versões guardadas dele serão excluídos definitivamente. Isso não pode ser desfeito.';
  }

  @override
  String get trashPurge => 'Excluir definitivamente';

  @override
  String trashPurged(String name) {
    return '\"$name\" excluído definitivamente.';
  }

  @override
  String get trashEmptyTitle => 'Esvaziar a lixeira?';

  @override
  String trashEmptyMessage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Os $count arquivos da lixeira serão excluídos',
      one: 'O arquivo da lixeira será excluído',
    );
    return '$_temp0 definitivamente. Isso não pode ser desfeito. Versões antigas de arquivos que ainda existem continuam guardadas.';
  }

  @override
  String get trashEmpty => 'Esvaziar lixeira';

  @override
  String get trashEmptied => 'Lixeira esvaziada.';

  @override
  String trashLoadFailed(String reason) {
    return 'Não foi possível carregar a lixeira. $reason';
  }

  @override
  String get trashEmptyState =>
      'A lixeira está vazia. O que você apagar, neste computador ou na web, aparece aqui e pode ser restaurado.';

  @override
  String trashDeletedAgo(String ago) {
    return 'apagado $ago';
  }

  @override
  String get versionsRestoreTitle => 'Restaurar esta versão?';

  @override
  String versionsRestoreMessage(String path, String date) {
    return '\"$path\" volta para a versão de $date. O conteúdo atual fica guardado em \"Versões anteriores\".';
  }

  @override
  String get versionsTitle => 'Versões anteriores';

  @override
  String versionsLoadFailed(String reason) {
    return 'Não foi possível carregar as versões anteriores. $reason';
  }

  @override
  String get versionsEmptyFolder =>
      'Nenhuma versão antiga guardada nesta pasta.';

  @override
  String get versionsEmptyFile =>
      'Este arquivo ainda não tem versões anteriores. Quando ele mudar, a versão de antes fica guardada aqui.';

  @override
  String get versionsSearchHint => 'Procurar um arquivo';

  @override
  String versionsRule(String rule, String usage) {
    return '$rule $usage Definido pelo administrador. Arquivos apagados também aparecem na Lixeira.';
  }

  @override
  String get versionsNoMatch =>
      'Nenhum arquivo com esse nome tem versões antigas.';

  @override
  String get versionsDeletedFromFolder => 'Apagado da pasta';

  @override
  String versionsLatest(String ago) {
    return 'mais recente $ago';
  }

  @override
  String get conflictsCannotOpenFile =>
      'Não foi possível abrir este arquivo neste computador. Ele pode ainda estar chegando; tente de novo em instantes.';

  @override
  String get conflictsEditedHere => 'Editada neste computador';

  @override
  String get conflictsEditedElsewhere => 'Editada em outro lugar';

  @override
  String get conflictsKeepCopyTitle => 'Ficar com a cópia em conflito?';

  @override
  String get conflictsKeepCurrentTitle => 'Ficar com a versão atual?';

  @override
  String conflictsKeepCopyMessage(String name) {
    return 'A cópia em conflito passa a ser a versão atual de \"$name\". A versão atual de agora fica guardada em \"Versões antigas\".';
  }

  @override
  String conflictsKeepCurrentMessage(String name) {
    return 'A cópia em conflito de \"$name\" sai da pasta e fica guardada em \"Versões anteriores\". A versão atual continua como está.';
  }

  @override
  String get conflictsKeepCopy => 'Ficar com a cópia';

  @override
  String get conflictsKeepCurrent => 'Ficar com a versão atual';

  @override
  String conflictsResolved(String name) {
    return 'Conflito de \"$name\" resolvido.';
  }

  @override
  String get conflictsTitle => 'Conflitos';

  @override
  String conflictsLoadFailed(String reason) {
    return 'Não foi possível carregar os conflitos. $reason';
  }

  @override
  String get conflictsEmpty => 'Nenhum conflito nesta pasta.';

  @override
  String get conflictsIntro =>
      'O mesmo arquivo foi alterado em dois lugares antes de sincronizar, então as duas versões foram guardadas. Compare e escolha com qual ficar.';

  @override
  String get conflictsCurrentVersion => 'Versão atual';

  @override
  String get conflictsOriginalMissing => 'O arquivo original não existe mais.';

  @override
  String get conflictsCopy => 'Cópia em conflito';

  @override
  String get conflictsCopyUnreadable => 'Não foi possível ler a cópia.';

  @override
  String get conflictsKeepConflictingCopy => 'Ficar com a cópia em conflito';

  @override
  String conflictsNewerBy(String later) {
    return 'Mais recente · $later';
  }

  @override
  String conflictsModifiedAt(String date) {
    return 'Alterado em $date';
  }

  @override
  String get conflictsOpen => 'Abrir';

  @override
  String get conflictsEmptyFile => 'Arquivo vazio';

  @override
  String conflictsLinesOnlyHere(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count linhas só nesta versão (em destaque)',
      one: '1 linha só nesta versão (em destaque)',
      zero: 'Nenhuma linha diferente da outra versão',
    );
    return '$_temp0';
  }

  @override
  String get activityTitle => 'Atividade recente';

  @override
  String get activityProblemsOnly => 'Só problemas';

  @override
  String get activityAllDays => 'Todos os dias';

  @override
  String get activityAllFolders => 'Todas as pastas';

  @override
  String get activityUnavailable =>
      'Não foi possível acompanhar a atividade agora. Ela volta sozinha quando a sincronização deste computador estiver pronta.';

  @override
  String get activityNoProblems =>
      'Nenhum problema registrado aqui. Tudo certo.';

  @override
  String get activityNoMatch => 'Nenhuma atividade com estes filtros.';

  @override
  String get activityEmpty =>
      'Nenhuma atividade nos últimos 14 dias.\nMudanças em pastas sincronizadas aparecem aqui em tempo real.';

  @override
  String get activityFolder => 'Pasta';

  @override
  String activityTimes(String text, int count) {
    return '$text · $count vezes';
  }

  @override
  String activityFromTo(String folder, String from, String to) {
    return '$folder · das $from às $to';
  }

  @override
  String activityCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count atividades',
      one: '1 atividade',
      zero: '$count atividades',
    );
    return '$_temp0';
  }

  @override
  String activityProblemCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count problemas',
      one: '1 problema',
      zero: '$count problemas',
    );
    return '$_temp0';
  }

  @override
  String get activityToday => 'Hoje';

  @override
  String get activityYesterday => 'Ontem';

  @override
  String activityWeekday(String day) {
    String _temp0 = intl.Intl.selectLogic(day, {
      '1': 'segunda-feira',
      '2': 'terça-feira',
      '3': 'quarta-feira',
      '4': 'quinta-feira',
      '5': 'sexta-feira',
      '6': 'sábado',
      'other': 'domingo',
    });
    return '$_temp0';
  }

  @override
  String activityMonth(String month) {
    String _temp0 = intl.Intl.selectLogic(month, {
      '1': 'janeiro',
      '2': 'fevereiro',
      '3': 'março',
      '4': 'abril',
      '5': 'maio',
      '6': 'junho',
      '7': 'julho',
      '8': 'agosto',
      '9': 'setembro',
      '10': 'outubro',
      '11': 'novembro',
      'other': 'dezembro',
    });
    return '$_temp0';
  }

  @override
  String activityDate(String weekday, String day, String month) {
    return '$weekday, $day de $month';
  }

  @override
  String activityDateWithYear(
    String weekday,
    String day,
    String month,
    String year,
  ) {
    return '$weekday, $day de $month de $year';
  }

  @override
  String get activityDefaultFolder => 'Pasta sincronizada';

  @override
  String get conflictsResolveAll => 'Resolver todos';

  @override
  String get conflictsBulkNewest => 'Ficar com a mais recente de cada um';

  @override
  String get conflictsBulkHere => 'Ficar com as editadas neste computador';

  @override
  String get conflictsBulkElsewhere =>
      'Ficar com as editadas em outro lugar (servidor ou outro aparelho)';

  @override
  String conflictsBulkConfirmTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Resolver $count conflitos?',
      one: 'Resolver 1 conflito?',
      zero: 'Nenhum conflito para resolver',
    );
    return '$_temp0';
  }

  @override
  String get conflictsBulkConfirmMessage =>
      'Em cada um, a versão escolhida fica e a outra é guardada como versão antiga do arquivo — nada se perde.';

  @override
  String conflictsBulkSkipped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count conflitos ficam para você escolher: não dá para saber de onde veio cada versão.',
      one: '1 conflito fica para você escolher: não dá para saber de onde veio cada versão.',
      zero: 'Todos podem ser resolvidos assim.',
    );
    return '$_temp0';
  }

  @override
  String get conflictsBulkNone =>
      'Nenhum conflito pode ser resolvido assim: não dá para saber de onde veio cada versão.';

  @override
  String conflictsBulkDone(int done, int total) {
    return '$done de $total conflitos resolvidos.';
  }

  @override
  String get conflictsKeepDeleted => 'Deixar apagado';

  @override
  String get conflictsKeepDeletedTitle => 'Deixar apagado?';

  @override
  String conflictsKeepDeletedMessage(String name) {
    return '\"$name\" continua apagado. A cópia em conflito vai para a Lixeira, de onde ainda pode ser restaurada.';
  }

  @override
  String get conflictsRestoreCopy => 'Restaurar a cópia';

  @override
  String get conflictsRestoreCopyTitle => 'Restaurar a cópia?';

  @override
  String conflictsRestoreCopyMessage(String name) {
    return 'A cópia em conflito volta para a pasta como \"$name\".';
  }

  @override
  String trashEmptying(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Esvaziando a lixeira ($count arquivos)… Com muitos arquivos, pode levar alguns minutos.',
      one: 'Esvaziando a lixeira…',
    );
    return '$_temp0';
  }

  @override
  String syncFoldersDownloadedAgain(String name) {
    return '\"$name\" volta a ser baixada neste computador.';
  }

  @override
  String syncFoldersServerOnlyNothingHere(String name) {
    return '\"$name\" fica só no servidor; não será baixada aqui.';
  }

  @override
  String syncFoldersChangeFailed(String name, String error) {
    return 'Não foi possível mudar \"$name\". $error';
  }

  @override
  String syncFoldersNotDownloadedTitle(String name) {
    return '\"$name\" não será mais baixada aqui';
  }

  @override
  String syncFoldersCopyStaysNotOnServer(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count arquivos dela só existem neste computador (ainda não chegaram ao servidor), por isso a cópia daqui fica.',
      one: '1 arquivo dela só existe neste computador (ainda não chegou ao servidor), por isso a cópia daqui fica.',
      zero:
          '$count arquivos dela só existem neste computador (ainda não chegaram ao servidor), por isso a cópia daqui fica.',
    );
    return '$_temp0';
  }

  @override
  String get syncFoldersGotIt => 'Entendi';

  @override
  String syncFoldersServerOnlyTitle(String name) {
    return '\"$name\" fica só no servidor';
  }

  @override
  String syncFoldersFreeSpaceOffer(String size) {
    return 'Ela não será mais baixada neste computador. A cópia que está aqui ($size) já está toda no servidor — pode ser apagada deste computador para liberar espaço. Nada muda no servidor nem nos outros aparelhos.';
  }

  @override
  String get syncFoldersKeepCopy => 'Manter a cópia';

  @override
  String get syncFoldersDeleteLocalCopy => 'Apagar a cópia daqui';

  @override
  String syncFoldersFreed(String size, String name) {
    return '$size liberados. \"$name\" continua no servidor.';
  }

  @override
  String syncFoldersDeleteLocalCopyFailed(String name) {
    return 'Não foi possível apagar a cópia de \"$name\" — algum arquivo pode estar aberto em outro programa. Feche e tente de novo.';
  }

  @override
  String get syncFoldersUseLocalTitle => 'Usar arquivos locais nesta pasta?';

  @override
  String get syncFoldersUseVirtualTitle =>
      'Usar arquivos virtuais nesta pasta?';

  @override
  String syncFoldersUseLocalBody(String name) {
    return 'Todos os arquivos de \"$name\" serão baixados para este computador. Os marcadores \".fbsync\" somem.';
  }

  @override
  String get syncFoldersUseVirtualBody =>
      'O que já está neste computador continua aqui. Os arquivos que ainda não estão aparecem como \"nome.fbsync\", sem ocupar espaço, e são baixados quando você abre. Para liberar espaço, use \"Liberar espaço\" num arquivo ou subpasta da lista.';

  @override
  String get syncFoldersDownloadAll => 'Baixar todos';

  @override
  String get syncFoldersUseVirtual => 'Usar arquivos virtuais';

  @override
  String syncFoldersDownloading(String name) {
    return 'Baixando \"$name\"…';
  }

  @override
  String syncFoldersPinned(String name) {
    return '\"$name\" fica sempre neste computador; baixando o que falta.';
  }

  @override
  String syncFoldersUnpinned(String name) {
    return 'O que já está aqui fica; arquivos novos de \"$name\" só serão baixados quando você abrir.';
  }

  @override
  String syncFoldersNothingHere(String name) {
    return 'Nada de \"$name\" estava neste computador.';
  }

  @override
  String get syncFoldersWentToServerTrash =>
      'Foram para a Lixeira do servidor.';

  @override
  String get syncFoldersFilesBack => 'Os arquivos voltaram a aparecer aqui.';

  @override
  String syncFoldersOneStayed(String name) {
    return '\"$name\" ficou: a cópia daqui ainda não chegou ao servidor.';
  }

  @override
  String syncFoldersManyStayed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count arquivos ficaram: a cópia daqui ainda não chegou ao servidor.',
      one: '1 arquivo ficou: a cópia daqui ainda não chegou ao servidor.',
      zero:
          '$count arquivos ficaram: a cópia daqui ainda não chegou ao servidor.',
    );
    return '$_temp0';
  }

  @override
  String syncFoldersOpenFailed(String path) {
    return 'Não foi possível abrir a pasta. Ela fica em $path.';
  }

  @override
  String syncFoldersTrashTitle(String name) {
    return 'Mover \"$name\" para a Lixeira?';
  }

  @override
  String get syncFoldersTrashBody =>
      'Sai deste computador e dos outros aparelhos. Dá para restaurar da Lixeira quando quiser.';

  @override
  String get syncFoldersMoveToTrash => 'Mover para a Lixeira';

  @override
  String syncFoldersDeleteFolderFailed(String error) {
    return 'Não foi possível excluir a pasta. $error';
  }

  @override
  String syncFoldersDeleteFileFailed(String error) {
    return 'Não foi possível excluir o arquivo. $error';
  }

  @override
  String syncFoldersWentToTrash(String name) {
    return '\"$name\" foi para a Lixeira.';
  }

  @override
  String get syncFoldersOpenTrash => 'Abrir Lixeira';

  @override
  String get syncFoldersRemoveTitle => 'Remover a pasta da sincronização?';

  @override
  String syncFoldersRemoveSharedBody(String path, String owner) {
    return 'A pasta \"$path\", de $owner, para de ser sincronizada neste computador. Nenhum arquivo é apagado: ela continua nos seus arquivos no servidor, como pasta de $owner.';
  }

  @override
  String syncFoldersRemoveBody(String name) {
    return '\"$name\" sai da sincronização da sua conta — e com ela de todos os seus aparelhos, não só deste computador. Nenhum arquivo é apagado: a cópia daqui e a do servidor continuam onde estão, só param de se atualizar uma pela outra. Para que apenas este computador pare, use \"Parar de sincronizar neste computador\".';
  }

  @override
  String syncFoldersRemoveOnDemandBody(String name) {
    return '\"$name\" sai da sincronização da sua conta — e com ela de todos os seus aparelhos, não só deste computador. Nenhum arquivo é apagado: a cópia daqui e a do servidor continuam onde estão, só param de se atualizar uma pela outra. Para que apenas este computador pare, use \"Parar de sincronizar neste computador\". Os marcadores \".fbsync\" saem deste computador; o que já foi baixado fica.';
  }

  @override
  String get syncFoldersRemoveSync => 'Remover a pasta da sincronização';

  @override
  String syncFoldersSyncsAgain(String name) {
    return '\"$name\" volta a sincronizar.';
  }

  @override
  String syncFoldersNowIgnored(String name) {
    return '\"$name\" agora é ignorado.';
  }

  @override
  String get syncFoldersUndo => 'Desfazer';

  @override
  String syncFoldersIgnoreNotSaved(String error) {
    return 'Pasta criada, mas a lista de itens ignorados não foi salva. $error';
  }

  @override
  String syncFoldersLocalInUse(String path) {
    return 'Esta pasta do computador já sincroniza, ou está dentro ou em volta de uma que já sincroniza ($path). Escolha outra.';
  }

  @override
  String syncFoldersCreateFailed(String error) {
    return 'Não foi possível criar a pasta. $error';
  }

  @override
  String get syncFoldersAdd => 'Sincronizar pasta';

  @override
  String get syncFoldersAddTooltip => 'Sincronizar pasta (Ctrl+N)';

  @override
  String get syncFoldersPrepareFailed =>
      'A sincronização deste computador não conseguiu iniciar. Tente de novo; se continuar, feche e abra o app.';

  @override
  String syncFoldersLoadFailed(String error) {
    return 'Não foi possível carregar as pastas. $error';
  }

  @override
  String get syncFoldersEmpty =>
      'Nenhuma pasta sincronizada neste computador ainda.\nEscolha uma pasta daqui e onde ela fica no servidor; a partir daí as duas se mantêm iguais sozinhas. O que já está na sua conta, em outro aparelho, fica em \"Outros aparelhos\".';

  @override
  String get syncFoldersEmptyAction => 'Escolher uma pasta para sincronizar';

  @override
  String get syncFoldersQuotaFull =>
      'Cota cheia: o que você adicionar ou alterar neste computador espera até haver espaço. Apagar continua funcionando — vai para a Lixeira; esvazie-a (aba Lixeira) para liberar espaço.';

  @override
  String syncFoldersPendingDeletes(String count) {
    return 'Você apagou $count arquivos que estão só no servidor. Apagar também no servidor (vão para a Lixeira)?';
  }

  @override
  String get syncFoldersRestore => 'Restaurar';

  @override
  String get syncFoldersDeleteOnServer => 'Apagar no servidor';

  @override
  String get syncFoldersChecking => 'Verificando…';

  @override
  String get syncFoldersResumeAll => 'Retomar toda a sincronização';

  @override
  String get syncFoldersPauseAll => 'Pausar toda a sincronização';

  @override
  String get syncFoldersRefreshTooltip => 'Atualizar (F5)';

  @override
  String get syncFoldersOpenLocal => 'Abrir a pasta neste computador';

  @override
  String get syncFoldersMenuConflicts => 'Conflitos';

  @override
  String get syncFoldersNone => 'nenhum';

  @override
  String get syncFoldersMenuErrors => 'Erros de sincronização';

  @override
  String get syncFoldersHasErrors => 'há erros';

  @override
  String get syncFoldersMenuVersions => 'Versões anteriores';

  @override
  String get syncFoldersIgnoredItems => 'Itens ignorados';

  @override
  String get syncFoldersUseLocal => 'Usar arquivos locais (baixar todos)';

  @override
  String get syncFoldersResume => 'Retomar';

  @override
  String get syncFoldersPause => 'Pausar';

  @override
  String get syncFoldersStopHere => 'Parar de sincronizar neste computador';

  @override
  String get syncFoldersOnThisComputer => 'Neste computador';

  @override
  String get syncFoldersOnServer => 'No servidor';

  @override
  String get syncFoldersCanEditHint => 'Você pode alterar os arquivos';

  @override
  String get syncFoldersReadOnlyHint =>
      'Alterações feitas neste computador não vão para o servidor';

  @override
  String syncFoldersCanEditFrom(String owner) {
    return 'Pode editar · de $owner';
  }

  @override
  String syncFoldersReadOnlyFrom(String owner) {
    return 'Só leitura · de $owner';
  }

  @override
  String get syncFoldersMode => 'Modo';

  @override
  String get syncFoldersVirtualHint => 'Só o que você abrir é baixado';

  @override
  String get syncFoldersVirtualFiles => 'Arquivos virtuais';

  @override
  String get syncFoldersNotDownloadedHere => 'Não baixadas neste computador';

  @override
  String syncFoldersSubfoldersServerOnly(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count subpastas só no servidor',
      one: '1 subpasta só no servidor',
      zero: '$count subpastas só no servidor',
    );
    return '$_temp0';
  }

  @override
  String syncFoldersIgnoreRules(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count regras em Itens ignorados',
      one: '1 regra em Itens ignorados',
      zero: '$count regras em Itens ignorados',
    );
    return '$_temp0';
  }

  @override
  String get syncFoldersSomeNotSynced => 'Alguns itens não sincronizam';

  @override
  String get syncFoldersSeeErrorDetails => 'Ver detalhes do erro';

  @override
  String get syncFoldersResolveConflicts => 'Resolver conflitos';

  @override
  String get syncFoldersProgress => 'Progresso da sincronização';

  @override
  String get syncFoldersMoreOptions => 'Mais opções';

  @override
  String syncFoldersTreeFailed(String error) {
    return 'Não foi possível listar os arquivos desta pasta. $error';
  }

  @override
  String get syncFoldersNoFiles => 'Nenhum arquivo aqui.';

  @override
  String syncFoldersAllIgnored(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Todos os $count arquivos são ignorados',
      one: 'O único arquivo é ignorado',
    );
    return '$_temp0';
  }

  @override
  String syncFoldersSomeIgnored(String ignored, String files) {
    return '$ignored de $files arquivos ignorados';
  }

  @override
  String get syncFoldersManage => 'Gerenciar';

  @override
  String get syncFoldersRevealFailed =>
      'Não foi possível abrir o gerenciador de arquivos.';

  @override
  String syncFoldersNodeOptionsIgnored(String name) {
    return 'Opções de $name (ignorado)';
  }

  @override
  String syncFoldersNodeOptions(String name) {
    return 'Opções de $name';
  }

  @override
  String get syncFoldersDownloadHere => 'Baixar neste computador';

  @override
  String get syncFoldersUnpin => 'Deixar de manter sempre aqui';

  @override
  String get syncFoldersPin => 'Manter sempre neste computador';

  @override
  String get syncFoldersPinnedByParent => 'A pasta acima já fica sempre aqui';

  @override
  String get syncFoldersUnpinHint => 'Volta a baixar só o que você abrir';

  @override
  String get syncFoldersPinHint => 'Baixa tudo e funciona sem internet';

  @override
  String get syncFoldersFreeSpace => 'Liberar espaço';

  @override
  String get syncFoldersFreeSpaceFolderHint =>
      'Os arquivos viram virtuais; abrem com dois cliques';

  @override
  String get syncFoldersFreeSpaceFileHint =>
      'Vira arquivo virtual; abre com dois cliques';

  @override
  String get syncFoldersDontDownloadHere => 'Não baixar neste computador';

  @override
  String get syncFoldersExcludedByParent =>
      'A pasta acima já está só no servidor';

  @override
  String get syncFoldersDownloadHereHint => 'Volta a ficar neste computador';

  @override
  String get syncFoldersDontDownloadHereHint =>
      'Continua no servidor e nos outros aparelhos';

  @override
  String get syncFoldersReveal => 'Mostrar na pasta';

  @override
  String get syncFoldersOnAllDevices => 'Em todos os aparelhos';

  @override
  String get syncFoldersUnignore => 'Voltar a sincronizar';

  @override
  String get syncFoldersIgnore => 'Ignorar';

  @override
  String get syncFoldersUnignoreHint =>
      'Volta a sincronizar em todos os aparelhos';

  @override
  String get syncFoldersIgnoreHint => 'Não sincroniza em nenhum aparelho';

  @override
  String get syncFoldersAlwaysHere => 'Sempre neste computador';

  @override
  String get syncFoldersServerOnly => 'Só no servidor';

  @override
  String get syncFoldersIgnored => 'Ignorado';

  @override
  String get syncFoldersIgnoreHelp =>
      'Um item por linha. Exemplos: *.tmp ignora todo arquivo .tmp; node_modules deixa de fora essa pasta onde ela estiver.';

  @override
  String get syncFoldersSave => 'Salvar';

  @override
  String get syncFoldersStopHereTitle =>
      'Parar de sincronizar neste computador?';

  @override
  String syncFoldersStopHereBody(String name) {
    return '\"$name\" deixa de sincronizar neste computador e volta para a lista de pastas que estão em outros aparelhos. Nenhum arquivo é apagado — nem os que já estão aqui, nem os do servidor, nem nos seus outros aparelhos.';
  }

  @override
  String syncFoldersStopHereOnDemandBody(String name) {
    return '\"$name\" deixa de sincronizar neste computador e volta para a lista de pastas que estão em outros aparelhos. Nenhum arquivo é apagado — nem os que já estão aqui, nem os do servidor, nem nos seus outros aparelhos. Os marcadores \".fbsync\" saem deste computador; o que já foi baixado fica.';
  }

  @override
  String get syncFoldersStopHereConfirm => 'Parar aqui';

  @override
  String syncFoldersStopHereDone(String name) {
    return '\"$name\" não sincroniza mais neste computador.';
  }

  @override
  String get syncFoldersNoneHereYet =>
      'Nenhuma pasta sincronizada neste computador ainda.';

  @override
  String syncFoldersStoppedHere(String reason) {
    return 'Parada neste computador: $reason';
  }

  @override
  String get stateIdle => 'Em dia';

  @override
  String get stateScanning => 'Verificando alterações';

  @override
  String get stateScanWaiting => 'Aguardando verificação';

  @override
  String get stateSyncPreparing => 'Preparando sincronização';

  @override
  String get stateSyncWaiting => 'Aguardando sincronização';

  @override
  String get stateSyncing => 'Sincronizando';

  @override
  String get stateError => 'Erro';

  @override
  String get stateDiskMissing => 'Disco ausente';

  @override
  String get stateQuotaFull => 'Cota cheia';

  @override
  String get statePaused => 'Pausada';

  @override
  String stateFileErrors(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count arquivos com erro',
      one: '1 arquivo com erro',
      zero: '$count arquivos com erro',
    );
    return '$_temp0';
  }

  @override
  String stateConflicts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count conflitos',
      one: '1 conflito',
      zero: '$count conflitos',
    );
    return '$_temp0';
  }

  @override
  String get stateChecking => 'Verificando estado…';

  @override
  String get stateUnavailable => 'Estado indisponível';

  @override
  String get stateServerUnreachable => 'Sem conexão com o servidor';

  @override
  String get panelShowDetails => 'Ver detalhes';

  @override
  String get panelHideDetails => 'Ocultar detalhes';

  @override
  String get updateBannerLater => 'Depois';

  @override
  String updateBannerDownloading(String version) {
    return 'Baixando a versão $version…';
  }

  @override
  String updateBannerDownloadingPct(String version, int percent) {
    return 'Baixando a versão $version… $percent%';
  }

  @override
  String updateBannerInstalling(String version) {
    return 'Instalando a versão $version. O app fecha e abre sozinho na versão nova.';
  }

  @override
  String updateBannerInstalled(String version) {
    return 'Versão $version instalada. Reinicie o app para usar.';
  }

  @override
  String get updateBannerRestartNow => 'Reiniciar agora';

  @override
  String updateBannerAvailable(String version) {
    return 'Nova versão $version disponível.';
  }

  @override
  String get updateBannerUpdate => 'Atualizar';

  @override
  String get shellSyncFolder => 'Sincronizar pasta';

  @override
  String get shellSyncFolderTooltip => 'Sincronizar pasta (Ctrl+N)';

  @override
  String get shellTabSync => 'Sincronização';

  @override
  String get shellTabActivity => 'Atividade';

  @override
  String get shellTabTrash => 'Lixeira';

  @override
  String get shellTabAccount => 'Conta';

  @override
  String get loginWrongCredentials => 'Usuário ou senha incorretos.';

  @override
  String get loginCannotConnect =>
      'Não foi possível conectar. Confira o endereço digitado e a sua conexão.';

  @override
  String get loginNotThisServer =>
      'Não há um File Browser Sync nesse endereço. Confira se ele está certo.';

  @override
  String get loginSubtitle => 'Acesse e sincronize seus arquivos';

  @override
  String get loginServer => 'Endereço do servidor';

  @override
  String get loginServerHint => 'https://nuvem.minhacasa.com';

  @override
  String get loginUser => 'Usuário';

  @override
  String get loginPassword => 'Senha';

  @override
  String get loginShowPassword => 'Mostrar senha';

  @override
  String get loginHidePassword => 'Ocultar senha';

  @override
  String get loginRequired => 'Obrigatório';

  @override
  String get loginRemember => 'Permanecer conectado';

  @override
  String get loginSubmit => 'Entrar';

  @override
  String get loginOpeningSession => 'Abrindo sua sessão…';

  @override
  String loginOpeningAt(String server) {
    return 'em $server';
  }

  @override
  String get loginServerSlow => 'O servidor está demorando para responder.';

  @override
  String loginRestoreUnreachable(String server) {
    return 'Não foi possível conectar a $server. Sua sessão continua salva.';
  }

  @override
  String get accountLogoutTitle => 'Sair da conta?';

  @override
  String get accountLogoutBody =>
      'A sincronização deste computador para até você entrar de novo. Nenhum arquivo é apagado, aqui nem no servidor.';

  @override
  String get accountLogout => 'Sair da conta';

  @override
  String get accountQuitTitle => 'Fechar o File Browser Sync?';

  @override
  String get accountQuitBody =>
      'A sincronização deste computador para até você abrir o app de novo. Para só esconder a janela e continuar sincronizando, feche a janela pelo ×.';

  @override
  String accountAutostartFailed(String error) {
    return 'Não foi possível mudar \"Iniciar com o sistema\". $error';
  }

  @override
  String get accountEngineTitle => 'Sincronização neste computador';

  @override
  String get accountEngineStatus => 'Situação';

  @override
  String get accountEngineNotStarted => 'Não iniciou';

  @override
  String get accountEngineActive => 'Ativa';

  @override
  String get accountEngineStarting => 'Iniciando…';

  @override
  String get accountEngineFailedHelp =>
      'A sincronização deste computador não conseguiu iniciar. Feche e abra o app de novo; se continuar, os detalhes técnicos abaixo ajudam no diagnóstico.';

  @override
  String get accountDevicesLoadFailed =>
      'Não foi possível carregar os dispositivos';

  @override
  String get accountDevicesEmpty => 'Nenhum dispositivo pareado ainda.';

  @override
  String accountThisComputer(String name) {
    return '$name (este computador)';
  }

  @override
  String accountDevicePairedOn(String date) {
    return 'Pareado em $date';
  }

  @override
  String get accountDevicesTitle => 'Dispositivos pareados';

  @override
  String get accountDevicesAndroidNote =>
      'O app Android envia e baixa arquivos direto pelo servidor, por isso não aparece nesta lista.';

  @override
  String get accountSpaceTitle => 'Espaço';

  @override
  String get accountQuotaFullHelp =>
      'Com a cota cheia, o que você adicionar ou alterar nas pastas espera até haver espaço; apagar continua funcionando. Para liberar, apague o que não precisa e esvazie a Lixeira (aba Lixeira).';

  @override
  String get accountRetentionTitle => 'Versões antigas e lixeira';

  @override
  String accountRetentionUsage(String usage, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count arquivos apagados',
      one: '1 arquivo apagado',
      zero: '$count arquivos apagados',
    );
    return '$usage $_temp0 na lixeira. Definido pelo administrador.';
  }

  @override
  String get accountTechnicalDetails => 'Detalhes técnicos';

  @override
  String get accountDeviceId => 'Identificador deste computador';

  @override
  String get accountStartError => 'Erro ao iniciar';

  @override
  String get newFolderPickLocalTitle => 'Escolha a pasta deste computador';

  @override
  String newFolderServerSize(String size, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count arquivos',
      one: '1 arquivo',
      zero: '$count arquivos',
    );
    return 'A pasta no servidor tem $size em $_temp0.';
  }

  @override
  String newFolderServerSizePartial(String size, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count arquivos',
      one: '1 arquivo',
      zero: '$count arquivos',
    );
    return 'A pasta no servidor tem mais de $size (mais de $_temp0).';
  }

  @override
  String get newFolderHintEmpty =>
      'Digite o nome da pasta: se já existir aí, é usada; senão, é criada.';

  @override
  String get newFolderHintChecking => 'Verificando no servidor…';

  @override
  String get newFolderHintExists =>
      'Pasta existente no servidor: o conteúdo dos dois lados será juntado.';

  @override
  String get newFolderHintWillCreate => 'Será criada no servidor.';

  @override
  String get newFolderHintIsFile =>
      'Já existe um arquivo com esse nome no servidor.';

  @override
  String get newFolderHintHoldsSynced =>
      'Já há uma pasta sincronizada dentro desta. Escolha outro nome.';

  @override
  String get newFolderHintSynced =>
      'Essa pasta (ou uma pasta dentro dela) já está sincronizada.';

  @override
  String get newFolderIntro =>
      'A pasta deste computador e a do servidor passam a ter o mesmo conteúdo, e cada mudança vai sozinha para o outro lado.';

  @override
  String get newFolderOnThisComputer => 'Neste computador';

  @override
  String get newFolderChooseLocal => 'Escolher pasta…';

  @override
  String get newFolderChangeLocal => 'Trocar…';

  @override
  String get newFolderNoLocal => 'Nenhuma pasta escolhida';

  @override
  String get newFolderOnServer => 'No servidor';

  @override
  String get newFolderServerFolder => 'Nome da pasta no servidor';

  @override
  String get newFolderServerFolderHint => 'ex: Projetos';

  @override
  String get newFolderServerLocation => 'Local no servidor';

  @override
  String newFolderServerIn(String place) {
    return 'Local: $place';
  }

  @override
  String get newFolderServerRoot => 'seus arquivos (raiz)';

  @override
  String get newFolderBrowse => 'Escolher local…';

  @override
  String get newFolderMode => 'Modo';

  @override
  String get newFolderThisDevice => 'computador';

  @override
  String get newFolderFilesHere => 'Arquivos neste computador';

  @override
  String get newFolderLocalFiles => 'Arquivos locais';

  @override
  String get newFolderVirtualFiles => 'Arquivos virtuais';

  @override
  String get newFolderVirtualHelp =>
      'Os arquivos aparecem aqui sem ocupar espaço (como \"nome.fbsync\") e são baixados quando você abre um deles com dois cliques. O que você criar ou abrir aqui sincroniza normalmente.';

  @override
  String get newFolderLocalHelp =>
      'Todos os arquivos da pasta são baixados para este computador e funcionam sem internet.';

  @override
  String get newFolderAdvanced => 'Opções avançadas';

  @override
  String get newFolderLabel => 'Nome na lista';

  @override
  String get newFolderLabelHelp =>
      'Como a pasta aparece na lista do app. Por padrão, o mesmo nome da pasta no servidor.';

  @override
  String get newFolderIgnored => 'Itens ignorados (opcional)';

  @override
  String get newFolderIgnoredHelp =>
      'Um item por linha. Exemplos: *.tmp ignora todo arquivo .tmp; node_modules deixa de fora essa pasta onde ela estiver. Dá para mudar depois pelo menu ⋮ da pasta.';

  @override
  String get newFolderMissingLocal =>
      'Falta escolher a pasta deste computador.';

  @override
  String get newFolderMissingServer => 'Falta escolher a pasta no servidor.';

  @override
  String get newFolderSubmit => 'Sincronizar';

  @override
  String get newFolderNameEmpty => 'Digite um nome para a pasta.';

  @override
  String get newFolderNameSlash => 'O nome não pode ter \"/\".';

  @override
  String get pickerHome => 'Início';

  @override
  String get pickerEmpty => 'Nenhuma pasta aqui dentro.';

  @override
  String pickerSharedCanEdit(String owner) {
    return 'Compartilhada por $owner · Pode editar';
  }

  @override
  String pickerSharedCanView(String owner) {
    return 'Compartilhada por $owner · Pode ver';
  }

  @override
  String get pickerAlreadySynced => 'Já sincronizada';

  @override
  String get pickerNewFolderName => 'Nome da nova pasta';

  @override
  String get pickerCreate => 'Criar';

  @override
  String get pickerNewFolderHere => 'Nova pasta aqui';

  @override
  String get pickerThisSynced =>
      'Esta pasta já está sincronizada: não dá para criar outra sincronização dentro dela.';

  @override
  String get pickerUseThis => 'Usar esta pasta';

  @override
  String pickerUse(String name) {
    return 'Usar \"$name\"';
  }

  @override
  String get otherDevicesTitle => 'Na sua conta, em outros aparelhos';

  @override
  String otherDevicesLoadFailed(String error) {
    return 'Não foi possível listar as pastas da sua conta. $error';
  }

  @override
  String otherDevicesPickFolder(String name) {
    return 'Escolha onde guardar \"$name\" neste computador.';
  }

  @override
  String otherDevicesDone(String name) {
    return '\"$name\" agora sincroniza neste computador.';
  }

  @override
  String otherDevicesFailed(String name, String error) {
    return 'Não foi possível sincronizar \"$name\" neste computador. $error';
  }

  @override
  String otherDevicesAdoptTitle(String name) {
    return 'Sincronizar \"$name\" neste computador';
  }

  @override
  String get otherDevicesAdoptLocalHint => 'Caminho da pasta neste computador';

  @override
  String get otherDevicesAdoptLocalMissing =>
      'Essa pasta não existe neste computador.';

  @override
  String get otherDevicesAdoptSubmit => 'Sincronizar aqui';

  @override
  String get accountAppVersion => 'Versão do app';

  @override
  String get loginPlainHttpWarning =>
      'Sem criptografia: a senha atravessaria a internet aberta. Use https://.';

  @override
  String get pickFolderUnavailable =>
      'O seletor de pastas deste sistema não abriu. Digite o caminho da pasta:';

  @override
  String get pickFolderUse => 'Usar esta pasta';
}
