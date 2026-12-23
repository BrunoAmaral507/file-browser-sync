import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_pt.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('pt'),
  ];

  /// No description provided for @trayOpen.
  ///
  /// In pt, this message translates to:
  /// **'Abrir File Browser Sync'**
  String get trayOpen;

  /// No description provided for @trayChecking.
  ///
  /// In pt, this message translates to:
  /// **'Verificando…'**
  String get trayChecking;

  /// No description provided for @trayPauseAll.
  ///
  /// In pt, this message translates to:
  /// **'Pausar toda a sincronização'**
  String get trayPauseAll;

  /// No description provided for @trayResumeAll.
  ///
  /// In pt, this message translates to:
  /// **'Retomar toda a sincronização'**
  String get trayResumeAll;

  /// No description provided for @trayQuit.
  ///
  /// In pt, this message translates to:
  /// **'Fechar o app (a sincronização para)'**
  String get trayQuit;

  /// No description provided for @trayTooltipStatus.
  ///
  /// In pt, this message translates to:
  /// **'File Browser Sync — {headline}'**
  String trayTooltipStatus(Object headline);

  /// No description provided for @closeAskTitle.
  ///
  /// In pt, this message translates to:
  /// **'Continuar sincronizando?'**
  String get closeAskTitle;

  /// No description provided for @closeAskBody.
  ///
  /// In pt, this message translates to:
  /// **'O File Browser Sync pode continuar sincronizando sem a janela aberta. Para vê-lo de novo, abra o app pelo menu de aplicativos.'**
  String get closeAskBody;

  /// No description provided for @closeAskRemember.
  ///
  /// In pt, this message translates to:
  /// **'Não perguntar de novo'**
  String get closeAskRemember;

  /// No description provided for @closeAskRememberHint.
  ///
  /// In pt, this message translates to:
  /// **'Dá para mudar em Conta → Preferências.'**
  String get closeAskRememberHint;

  /// No description provided for @notifBackgroundTitle.
  ///
  /// In pt, this message translates to:
  /// **'O File Browser Sync continua sincronizando'**
  String get notifBackgroundTitle;

  /// No description provided for @notifBackgroundBody.
  ///
  /// In pt, this message translates to:
  /// **'A janela foi fechada, mas seus arquivos seguem sincronizando. Para parar de vez, use \"Fechar o app\" na aba Conta (ou no ícone da bandeja).'**
  String get notifBackgroundBody;

  /// No description provided for @notifProblemTitle.
  ///
  /// In pt, this message translates to:
  /// **'File Browser Sync: {headline}'**
  String notifProblemTitle(Object headline);

  /// No description provided for @notifProblemBody.
  ///
  /// In pt, this message translates to:
  /// **'Abra o app para ver o que aconteceu.'**
  String get notifProblemBody;

  /// No description provided for @notifSyncErrorTitle.
  ///
  /// In pt, this message translates to:
  /// **'Erro de sincronização'**
  String get notifSyncErrorTitle;

  /// No description provided for @notifSyncErrorFolder.
  ///
  /// In pt, this message translates to:
  /// **'Pasta'**
  String get notifSyncErrorFolder;

  /// No description provided for @notifSyncErrorSomeFolder.
  ///
  /// In pt, this message translates to:
  /// **'uma pasta'**
  String get notifSyncErrorSomeFolder;

  /// No description provided for @notifSyncErrorMany.
  ///
  /// In pt, this message translates to:
  /// **'{count} erros de sincronização em {folder}'**
  String notifSyncErrorMany(Object count, Object folder);

  /// No description provided for @placeholderSignInTitle.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível baixar'**
  String get placeholderSignInTitle;

  /// No description provided for @placeholderSignInBody.
  ///
  /// In pt, this message translates to:
  /// **'Entre no File Browser Sync (abra o app) para baixar arquivos que estão só no servidor.'**
  String get placeholderSignInBody;

  /// No description provided for @placeholderDownloadingTitle.
  ///
  /// In pt, this message translates to:
  /// **'Baixando {name}'**
  String placeholderDownloadingTitle(Object name);

  /// No description provided for @placeholderDownloadingBody.
  ///
  /// In pt, this message translates to:
  /// **'{size} — abre sozinho quando terminar.'**
  String placeholderDownloadingBody(Object size);

  /// No description provided for @placeholderNotVirtualTitle.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível abrir \"{name}\"'**
  String placeholderNotVirtualTitle(Object name);

  /// No description provided for @placeholderNotVirtualBody.
  ///
  /// In pt, this message translates to:
  /// **'Ele não está numa pasta com arquivos virtuais neste computador.'**
  String get placeholderNotVirtualBody;

  /// No description provided for @placeholderFailedTitle.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível baixar \"{name}\"'**
  String placeholderFailedTitle(Object name);

  /// No description provided for @placeholderFailedBody.
  ///
  /// In pt, this message translates to:
  /// **'Confira a conexão com o servidor e tente de novo. {error}'**
  String placeholderFailedBody(Object error);

  /// No description provided for @onDemandFolderNotHere.
  ///
  /// In pt, this message translates to:
  /// **'pasta não está neste computador'**
  String get onDemandFolderNotHere;

  /// No description provided for @onDemandGoneFromServer.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" não está mais no servidor'**
  String onDemandGoneFromServer(Object name);

  /// No description provided for @onDemandTimeout.
  ///
  /// In pt, this message translates to:
  /// **'download demorou demais'**
  String get onDemandTimeout;

  /// No description provided for @shareOneTitle.
  ///
  /// In pt, this message translates to:
  /// **'Compartilhado com você'**
  String get shareOneTitle;

  /// No description provided for @shareOneBody.
  ///
  /// In pt, this message translates to:
  /// **'{owner} compartilhou “{name}” com você. Sincronize para ter neste computador.'**
  String shareOneBody(Object owner, Object name);

  /// No description provided for @shareManyTitle.
  ///
  /// In pt, this message translates to:
  /// **'Compartilhados com você'**
  String get shareManyTitle;

  /// No description provided for @shareManyBody.
  ///
  /// In pt, this message translates to:
  /// **'{count} itens novos foram compartilhados com você. Sincronize os que quiser ter neste computador.'**
  String shareManyBody(Object count);

  /// No description provided for @shareViewOnWeb.
  ///
  /// In pt, this message translates to:
  /// **'Ver na web'**
  String get shareViewOnWeb;

  /// No description provided for @shareSync.
  ///
  /// In pt, this message translates to:
  /// **'Sincronizar'**
  String get shareSync;

  /// No description provided for @trashQuotaTitle.
  ///
  /// In pt, this message translates to:
  /// **'Cota quase cheia'**
  String get trashQuotaTitle;

  /// No description provided for @trashQuotaBody.
  ///
  /// In pt, this message translates to:
  /// **'{files, plural, =0{{files} arquivos apagados neste computador ({size}) foram} =1{1 arquivo apagado neste computador ({size}) foi} other{{files} arquivos apagados neste computador ({size}) foram}} para a Lixeira, que continua ocupando sua cota (usa {used} de {total}). Esvazie a Lixeira para liberar espaço.'**
  String trashQuotaBody(int files, String size, String used, String total);

  /// No description provided for @trashQuotaOpen.
  ///
  /// In pt, this message translates to:
  /// **'Abrir Lixeira'**
  String get trashQuotaOpen;

  /// No description provided for @updateNotifTitle.
  ///
  /// In pt, this message translates to:
  /// **'Nova versão do File Browser Sync'**
  String get updateNotifTitle;

  /// No description provided for @updateNotifBody.
  ///
  /// In pt, this message translates to:
  /// **'A versão {version} está disponível.'**
  String updateNotifBody(Object version);

  /// No description provided for @updateNotifAction.
  ///
  /// In pt, this message translates to:
  /// **'Atualizar'**
  String get updateNotifAction;

  /// No description provided for @updateDebOpened.
  ///
  /// In pt, this message translates to:
  /// **'O instalador do sistema abriu com o pacote (salvo em ~/Downloads). Depois de instalar, feche e abra o app.'**
  String get updateDebOpened;

  /// No description provided for @updateDebCancelled.
  ///
  /// In pt, this message translates to:
  /// **'A instalação foi cancelada ou não deu certo. O pacote ficou em ~/Downloads/{name}.'**
  String updateDebCancelled(Object name);

  /// No description provided for @updateDownloadFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível baixar. {error}'**
  String updateDownloadFailed(Object error);

  /// No description provided for @eventOnThisDevice.
  ///
  /// In pt, this message translates to:
  /// **'neste computador'**
  String get eventOnThisDevice;

  /// No description provided for @eventOnServer.
  ///
  /// In pt, this message translates to:
  /// **'no servidor'**
  String get eventOnServer;

  /// No description provided for @eventItemFailed.
  ///
  /// In pt, this message translates to:
  /// **'Falha ao sincronizar {item} {where}: {error}'**
  String eventItemFailed(Object item, Object where, Object error);

  /// No description provided for @eventDeleted.
  ///
  /// In pt, this message translates to:
  /// **'Apagado {where}'**
  String eventDeleted(Object where);

  /// No description provided for @eventReceivedHere.
  ///
  /// In pt, this message translates to:
  /// **'Recebido neste computador'**
  String get eventReceivedHere;

  /// No description provided for @eventUpdatedOnServer.
  ///
  /// In pt, this message translates to:
  /// **'Atualizado no servidor'**
  String get eventUpdatedOnServer;

  /// No description provided for @eventSyncDone.
  ///
  /// In pt, this message translates to:
  /// **'Sincronização concluída'**
  String get eventSyncDone;

  /// No description provided for @eventFolderError.
  ///
  /// In pt, this message translates to:
  /// **'Erro ao sincronizar {item} {where}: {error}'**
  String eventFolderError(Object item, Object where, Object error);

  /// No description provided for @transferSending.
  ///
  /// In pt, this message translates to:
  /// **'Enviando {done} de {total}'**
  String transferSending(Object done, Object total);

  /// No description provided for @transferReceiving.
  ///
  /// In pt, this message translates to:
  /// **'Recebendo {done} de {total}'**
  String transferReceiving(Object done, Object total);

  /// No description provided for @transferFilesLeft.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{faltam {count} arquivos} =1{falta 1 arquivo} other{faltam {count} arquivos}}'**
  String transferFilesLeft(int count);

  /// No description provided for @syncBinaryMissing.
  ///
  /// In pt, this message translates to:
  /// **'o componente de sincronização (data/{binary}) não está junto do app — reinstale o app. Em desenvolvimento: rode {script} ou defina FBSYNC_SYNCTHING_BINARY.'**
  String syncBinaryMissing(Object binary, Object script);

  /// No description provided for @syncServerNoDeviceId.
  ///
  /// In pt, this message translates to:
  /// **'servidor não reportou seu Device ID de sincronização'**
  String get syncServerNoDeviceId;

  /// No description provided for @appTitle.
  ///
  /// In pt, this message translates to:
  /// **'File Browser Sync'**
  String get appTitle;

  /// No description provided for @commonCancel.
  ///
  /// In pt, this message translates to:
  /// **'Cancelar'**
  String get commonCancel;

  /// No description provided for @commonClose.
  ///
  /// In pt, this message translates to:
  /// **'Fechar'**
  String get commonClose;

  /// No description provided for @commonTryAgain.
  ///
  /// In pt, this message translates to:
  /// **'Tentar de novo'**
  String get commonTryAgain;

  /// No description provided for @commonLoading.
  ///
  /// In pt, this message translates to:
  /// **'Carregando…'**
  String get commonLoading;

  /// No description provided for @prefsTitle.
  ///
  /// In pt, this message translates to:
  /// **'Preferências'**
  String get prefsTitle;

  /// No description provided for @prefsStartOnLogin.
  ///
  /// In pt, this message translates to:
  /// **'Iniciar com o sistema'**
  String get prefsStartOnLogin;

  /// No description provided for @prefsNotifyOnSyncError.
  ///
  /// In pt, this message translates to:
  /// **'Notificar quando a sincronização falhar'**
  String get prefsNotifyOnSyncError;

  /// No description provided for @prefsCloseWindow.
  ///
  /// In pt, this message translates to:
  /// **'Ao fechar a janela'**
  String get prefsCloseWindow;

  /// No description provided for @prefsCloseAsk.
  ///
  /// In pt, this message translates to:
  /// **'Perguntar'**
  String get prefsCloseAsk;

  /// No description provided for @prefsCloseBackground.
  ///
  /// In pt, this message translates to:
  /// **'Continuar em segundo plano'**
  String get prefsCloseBackground;

  /// No description provided for @prefsCloseQuit.
  ///
  /// In pt, this message translates to:
  /// **'Fechar o app'**
  String get prefsCloseQuit;

  /// No description provided for @prefsTheme.
  ///
  /// In pt, this message translates to:
  /// **'Tema'**
  String get prefsTheme;

  /// No description provided for @prefsThemeSystem.
  ///
  /// In pt, this message translates to:
  /// **'Automático'**
  String get prefsThemeSystem;

  /// No description provided for @prefsThemeLight.
  ///
  /// In pt, this message translates to:
  /// **'Claro'**
  String get prefsThemeLight;

  /// No description provided for @prefsThemeDark.
  ///
  /// In pt, this message translates to:
  /// **'Escuro'**
  String get prefsThemeDark;

  /// No description provided for @prefsLanguage.
  ///
  /// In pt, this message translates to:
  /// **'Idioma'**
  String get prefsLanguage;

  /// No description provided for @prefsLanguageSystem.
  ///
  /// In pt, this message translates to:
  /// **'Automático'**
  String get prefsLanguageSystem;

  /// No description provided for @prefsLanguagePt.
  ///
  /// In pt, this message translates to:
  /// **'Português'**
  String get prefsLanguagePt;

  /// No description provided for @prefsLanguageEn.
  ///
  /// In pt, this message translates to:
  /// **'English'**
  String get prefsLanguageEn;

  /// No description provided for @historyCannotOpenFileManager.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível abrir o gerenciador de arquivos.'**
  String get historyCannotOpenFileManager;

  /// No description provided for @historyOpenFolder.
  ///
  /// In pt, this message translates to:
  /// **'Abrir a pasta'**
  String get historyOpenFolder;

  /// No description provided for @historyShowInFolder.
  ///
  /// In pt, this message translates to:
  /// **'Mostrar na pasta'**
  String get historyShowInFolder;

  /// No description provided for @historyRefreshTooltip.
  ///
  /// In pt, this message translates to:
  /// **'Atualizar (F5)'**
  String get historyRefreshTooltip;

  /// No description provided for @syncErrorsTitle.
  ///
  /// In pt, this message translates to:
  /// **'Erros de sincronização'**
  String get syncErrorsTitle;

  /// No description provided for @syncErrorsLoadFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível carregar os erros desta pasta. {reason}'**
  String syncErrorsLoadFailed(String reason);

  /// No description provided for @syncErrorsEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Nenhum erro de sincronização nesta pasta.'**
  String get syncErrorsEmpty;

  /// No description provided for @syncErrorsWholeFolder.
  ///
  /// In pt, this message translates to:
  /// **'A pasta inteira'**
  String get syncErrorsWholeFolder;

  /// No description provided for @syncErrorsOnThisComputer.
  ///
  /// In pt, this message translates to:
  /// **'Neste computador: {reason}'**
  String syncErrorsOnThisComputer(String reason);

  /// No description provided for @syncErrorsOnServer.
  ///
  /// In pt, this message translates to:
  /// **'No servidor: {reason}'**
  String syncErrorsOnServer(String reason);

  /// No description provided for @historyRestored.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" restaurado.'**
  String historyRestored(String name);

  /// No description provided for @historyRestore.
  ///
  /// In pt, this message translates to:
  /// **'Restaurar'**
  String get historyRestore;

  /// No description provided for @historySetByAdmin.
  ///
  /// In pt, this message translates to:
  /// **'{rule} Definido pelo administrador.'**
  String historySetByAdmin(String rule);

  /// No description provided for @historyVersionCount.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} versões} =1{1 versão} other{{count} versões}}'**
  String historyVersionCount(int count);

  /// No description provided for @trashTitle.
  ///
  /// In pt, this message translates to:
  /// **'Lixeira'**
  String get trashTitle;

  /// No description provided for @trashPurgeTitle.
  ///
  /// In pt, this message translates to:
  /// **'Excluir definitivamente?'**
  String get trashPurgeTitle;

  /// No description provided for @trashPurgeMessage.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" e todas as versões guardadas dele serão excluídos definitivamente. Isso não pode ser desfeito.'**
  String trashPurgeMessage(String name);

  /// No description provided for @trashPurge.
  ///
  /// In pt, this message translates to:
  /// **'Excluir definitivamente'**
  String get trashPurge;

  /// No description provided for @trashPurged.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" excluído definitivamente.'**
  String trashPurged(String name);

  /// No description provided for @trashEmptyTitle.
  ///
  /// In pt, this message translates to:
  /// **'Esvaziar a lixeira?'**
  String get trashEmptyTitle;

  /// No description provided for @trashEmptyMessage.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =1{O arquivo da lixeira será excluído} other{Os {count} arquivos da lixeira serão excluídos}} definitivamente. Isso não pode ser desfeito. Versões antigas de arquivos que ainda existem continuam guardadas.'**
  String trashEmptyMessage(int count);

  /// No description provided for @trashEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Esvaziar lixeira'**
  String get trashEmpty;

  /// No description provided for @trashEmptied.
  ///
  /// In pt, this message translates to:
  /// **'Lixeira esvaziada.'**
  String get trashEmptied;

  /// No description provided for @trashLoadFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível carregar a lixeira. {reason}'**
  String trashLoadFailed(String reason);

  /// No description provided for @trashEmptyState.
  ///
  /// In pt, this message translates to:
  /// **'A lixeira está vazia. O que você apagar, neste computador ou na web, aparece aqui e pode ser restaurado.'**
  String get trashEmptyState;

  /// No description provided for @trashDeletedAgo.
  ///
  /// In pt, this message translates to:
  /// **'apagado {ago}'**
  String trashDeletedAgo(String ago);

  /// No description provided for @versionsRestoreTitle.
  ///
  /// In pt, this message translates to:
  /// **'Restaurar esta versão?'**
  String get versionsRestoreTitle;

  /// No description provided for @versionsRestoreMessage.
  ///
  /// In pt, this message translates to:
  /// **'\"{path}\" volta para a versão de {date}. O conteúdo atual fica guardado em \"Versões anteriores\".'**
  String versionsRestoreMessage(String path, String date);

  /// No description provided for @versionsTitle.
  ///
  /// In pt, this message translates to:
  /// **'Versões anteriores'**
  String get versionsTitle;

  /// No description provided for @versionsLoadFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível carregar as versões anteriores. {reason}'**
  String versionsLoadFailed(String reason);

  /// No description provided for @versionsEmptyFolder.
  ///
  /// In pt, this message translates to:
  /// **'Nenhuma versão antiga guardada nesta pasta.'**
  String get versionsEmptyFolder;

  /// No description provided for @versionsEmptyFile.
  ///
  /// In pt, this message translates to:
  /// **'Este arquivo ainda não tem versões anteriores. Quando ele mudar, a versão de antes fica guardada aqui.'**
  String get versionsEmptyFile;

  /// No description provided for @versionsSearchHint.
  ///
  /// In pt, this message translates to:
  /// **'Procurar um arquivo'**
  String get versionsSearchHint;

  /// No description provided for @versionsRule.
  ///
  /// In pt, this message translates to:
  /// **'{rule} {usage} Definido pelo administrador. Arquivos apagados também aparecem na Lixeira.'**
  String versionsRule(String rule, String usage);

  /// No description provided for @versionsNoMatch.
  ///
  /// In pt, this message translates to:
  /// **'Nenhum arquivo com esse nome tem versões antigas.'**
  String get versionsNoMatch;

  /// No description provided for @versionsDeletedFromFolder.
  ///
  /// In pt, this message translates to:
  /// **'Apagado da pasta'**
  String get versionsDeletedFromFolder;

  /// No description provided for @versionsLatest.
  ///
  /// In pt, this message translates to:
  /// **'mais recente {ago}'**
  String versionsLatest(String ago);

  /// No description provided for @conflictsCannotOpenFile.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível abrir este arquivo neste computador. Ele pode ainda estar chegando; tente de novo em instantes.'**
  String get conflictsCannotOpenFile;

  /// No description provided for @conflictsEditedHere.
  ///
  /// In pt, this message translates to:
  /// **'Editada neste computador'**
  String get conflictsEditedHere;

  /// No description provided for @conflictsEditedElsewhere.
  ///
  /// In pt, this message translates to:
  /// **'Editada em outro lugar'**
  String get conflictsEditedElsewhere;

  /// No description provided for @conflictsKeepCopyTitle.
  ///
  /// In pt, this message translates to:
  /// **'Ficar com a cópia em conflito?'**
  String get conflictsKeepCopyTitle;

  /// No description provided for @conflictsKeepCurrentTitle.
  ///
  /// In pt, this message translates to:
  /// **'Ficar com a versão atual?'**
  String get conflictsKeepCurrentTitle;

  /// No description provided for @conflictsKeepCopyMessage.
  ///
  /// In pt, this message translates to:
  /// **'A cópia em conflito passa a ser a versão atual de \"{name}\". A versão atual de agora fica guardada em \"Versões antigas\".'**
  String conflictsKeepCopyMessage(String name);

  /// No description provided for @conflictsKeepCurrentMessage.
  ///
  /// In pt, this message translates to:
  /// **'A cópia em conflito de \"{name}\" sai da pasta e fica guardada em \"Versões anteriores\". A versão atual continua como está.'**
  String conflictsKeepCurrentMessage(String name);

  /// No description provided for @conflictsKeepCopy.
  ///
  /// In pt, this message translates to:
  /// **'Ficar com a cópia'**
  String get conflictsKeepCopy;

  /// No description provided for @conflictsKeepCurrent.
  ///
  /// In pt, this message translates to:
  /// **'Ficar com a versão atual'**
  String get conflictsKeepCurrent;

  /// No description provided for @conflictsResolved.
  ///
  /// In pt, this message translates to:
  /// **'Conflito de \"{name}\" resolvido.'**
  String conflictsResolved(String name);

  /// No description provided for @conflictsTitle.
  ///
  /// In pt, this message translates to:
  /// **'Conflitos'**
  String get conflictsTitle;

  /// No description provided for @conflictsLoadFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível carregar os conflitos. {reason}'**
  String conflictsLoadFailed(String reason);

  /// No description provided for @conflictsEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Nenhum conflito nesta pasta.'**
  String get conflictsEmpty;

  /// No description provided for @conflictsIntro.
  ///
  /// In pt, this message translates to:
  /// **'O mesmo arquivo foi alterado em dois lugares antes de sincronizar, então as duas versões foram guardadas. Compare e escolha com qual ficar.'**
  String get conflictsIntro;

  /// No description provided for @conflictsCurrentVersion.
  ///
  /// In pt, this message translates to:
  /// **'Versão atual'**
  String get conflictsCurrentVersion;

  /// No description provided for @conflictsOriginalMissing.
  ///
  /// In pt, this message translates to:
  /// **'O arquivo original não existe mais.'**
  String get conflictsOriginalMissing;

  /// No description provided for @conflictsCopy.
  ///
  /// In pt, this message translates to:
  /// **'Cópia em conflito'**
  String get conflictsCopy;

  /// No description provided for @conflictsCopyUnreadable.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível ler a cópia.'**
  String get conflictsCopyUnreadable;

  /// No description provided for @conflictsKeepConflictingCopy.
  ///
  /// In pt, this message translates to:
  /// **'Ficar com a cópia em conflito'**
  String get conflictsKeepConflictingCopy;

  /// No description provided for @conflictsNewerBy.
  ///
  /// In pt, this message translates to:
  /// **'Mais recente · {later}'**
  String conflictsNewerBy(String later);

  /// No description provided for @conflictsModifiedAt.
  ///
  /// In pt, this message translates to:
  /// **'Alterado em {date}'**
  String conflictsModifiedAt(String date);

  /// No description provided for @conflictsOpen.
  ///
  /// In pt, this message translates to:
  /// **'Abrir'**
  String get conflictsOpen;

  /// No description provided for @conflictsEmptyFile.
  ///
  /// In pt, this message translates to:
  /// **'Arquivo vazio'**
  String get conflictsEmptyFile;

  /// No description provided for @conflictsLinesOnlyHere.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{Nenhuma linha diferente da outra versão} =1{1 linha só nesta versão (em destaque)} other{{count} linhas só nesta versão (em destaque)}}'**
  String conflictsLinesOnlyHere(int count);

  /// No description provided for @activityTitle.
  ///
  /// In pt, this message translates to:
  /// **'Atividade recente'**
  String get activityTitle;

  /// No description provided for @activityProblemsOnly.
  ///
  /// In pt, this message translates to:
  /// **'Só problemas'**
  String get activityProblemsOnly;

  /// No description provided for @activityAllDays.
  ///
  /// In pt, this message translates to:
  /// **'Todos os dias'**
  String get activityAllDays;

  /// No description provided for @activityAllFolders.
  ///
  /// In pt, this message translates to:
  /// **'Todas as pastas'**
  String get activityAllFolders;

  /// No description provided for @activityUnavailable.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível acompanhar a atividade agora. Ela volta sozinha quando a sincronização deste computador estiver pronta.'**
  String get activityUnavailable;

  /// No description provided for @activityNoProblems.
  ///
  /// In pt, this message translates to:
  /// **'Nenhum problema registrado aqui. Tudo certo.'**
  String get activityNoProblems;

  /// No description provided for @activityNoMatch.
  ///
  /// In pt, this message translates to:
  /// **'Nenhuma atividade com estes filtros.'**
  String get activityNoMatch;

  /// No description provided for @activityEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Nenhuma atividade nos últimos 14 dias.\nMudanças em pastas sincronizadas aparecem aqui em tempo real.'**
  String get activityEmpty;

  /// No description provided for @activityFolder.
  ///
  /// In pt, this message translates to:
  /// **'Pasta'**
  String get activityFolder;

  /// No description provided for @activityTimes.
  ///
  /// In pt, this message translates to:
  /// **'{text} · {count} vezes'**
  String activityTimes(String text, int count);

  /// No description provided for @activityFromTo.
  ///
  /// In pt, this message translates to:
  /// **'{folder} · das {from} às {to}'**
  String activityFromTo(String folder, String from, String to);

  /// No description provided for @activityCount.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} atividades} =1{1 atividade} other{{count} atividades}}'**
  String activityCount(int count);

  /// No description provided for @activityProblemCount.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} problemas} =1{1 problema} other{{count} problemas}}'**
  String activityProblemCount(int count);

  /// No description provided for @activityToday.
  ///
  /// In pt, this message translates to:
  /// **'Hoje'**
  String get activityToday;

  /// No description provided for @activityYesterday.
  ///
  /// In pt, this message translates to:
  /// **'Ontem'**
  String get activityYesterday;

  /// No description provided for @activityWeekday.
  ///
  /// In pt, this message translates to:
  /// **'{day, select, 1{segunda-feira} 2{terça-feira} 3{quarta-feira} 4{quinta-feira} 5{sexta-feira} 6{sábado} other{domingo}}'**
  String activityWeekday(String day);

  /// No description provided for @activityMonth.
  ///
  /// In pt, this message translates to:
  /// **'{month, select, 1{janeiro} 2{fevereiro} 3{março} 4{abril} 5{maio} 6{junho} 7{julho} 8{agosto} 9{setembro} 10{outubro} 11{novembro} other{dezembro}}'**
  String activityMonth(String month);

  /// No description provided for @activityDate.
  ///
  /// In pt, this message translates to:
  /// **'{weekday}, {day} de {month}'**
  String activityDate(String weekday, String day, String month);

  /// No description provided for @activityDateWithYear.
  ///
  /// In pt, this message translates to:
  /// **'{weekday}, {day} de {month} de {year}'**
  String activityDateWithYear(
    String weekday,
    String day,
    String month,
    String year,
  );

  /// No description provided for @activityDefaultFolder.
  ///
  /// In pt, this message translates to:
  /// **'Pasta sincronizada'**
  String get activityDefaultFolder;

  /// No description provided for @conflictsResolveAll.
  ///
  /// In pt, this message translates to:
  /// **'Resolver todos'**
  String get conflictsResolveAll;

  /// No description provided for @conflictsBulkNewest.
  ///
  /// In pt, this message translates to:
  /// **'Ficar com a mais recente de cada um'**
  String get conflictsBulkNewest;

  /// No description provided for @conflictsBulkHere.
  ///
  /// In pt, this message translates to:
  /// **'Ficar com as editadas neste computador'**
  String get conflictsBulkHere;

  /// No description provided for @conflictsBulkElsewhere.
  ///
  /// In pt, this message translates to:
  /// **'Ficar com as editadas em outro lugar (servidor ou outro aparelho)'**
  String get conflictsBulkElsewhere;

  /// No description provided for @conflictsBulkConfirmTitle.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{Nenhum conflito para resolver} =1{Resolver 1 conflito?} other{Resolver {count} conflitos?}}'**
  String conflictsBulkConfirmTitle(int count);

  /// No description provided for @conflictsBulkConfirmMessage.
  ///
  /// In pt, this message translates to:
  /// **'Em cada um, a versão escolhida fica e a outra é guardada como versão antiga do arquivo — nada se perde.'**
  String get conflictsBulkConfirmMessage;

  /// No description provided for @conflictsBulkSkipped.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{Todos podem ser resolvidos assim.} =1{1 conflito fica para você escolher: não dá para saber de onde veio cada versão.} other{{count} conflitos ficam para você escolher: não dá para saber de onde veio cada versão.}}'**
  String conflictsBulkSkipped(int count);

  /// No description provided for @conflictsBulkNone.
  ///
  /// In pt, this message translates to:
  /// **'Nenhum conflito pode ser resolvido assim: não dá para saber de onde veio cada versão.'**
  String get conflictsBulkNone;

  /// No description provided for @conflictsBulkDone.
  ///
  /// In pt, this message translates to:
  /// **'{done} de {total} conflitos resolvidos.'**
  String conflictsBulkDone(int done, int total);

  /// No description provided for @conflictsKeepDeleted.
  ///
  /// In pt, this message translates to:
  /// **'Deixar apagado'**
  String get conflictsKeepDeleted;

  /// No description provided for @conflictsKeepDeletedTitle.
  ///
  /// In pt, this message translates to:
  /// **'Deixar apagado?'**
  String get conflictsKeepDeletedTitle;

  /// No description provided for @conflictsKeepDeletedMessage.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" continua apagado. A cópia em conflito vai para a Lixeira, de onde ainda pode ser restaurada.'**
  String conflictsKeepDeletedMessage(String name);

  /// No description provided for @conflictsRestoreCopy.
  ///
  /// In pt, this message translates to:
  /// **'Restaurar a cópia'**
  String get conflictsRestoreCopy;

  /// No description provided for @conflictsRestoreCopyTitle.
  ///
  /// In pt, this message translates to:
  /// **'Restaurar a cópia?'**
  String get conflictsRestoreCopyTitle;

  /// No description provided for @conflictsRestoreCopyMessage.
  ///
  /// In pt, this message translates to:
  /// **'A cópia em conflito volta para a pasta como \"{name}\".'**
  String conflictsRestoreCopyMessage(String name);

  /// No description provided for @trashEmptying.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =1{Esvaziando a lixeira…} other{Esvaziando a lixeira ({count} arquivos)… Com muitos arquivos, pode levar alguns minutos.}}'**
  String trashEmptying(int count);

  /// No description provided for @syncFoldersDownloadedAgain.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" volta a ser baixada neste computador.'**
  String syncFoldersDownloadedAgain(String name);

  /// No description provided for @syncFoldersServerOnlyNothingHere.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" fica só no servidor; não será baixada aqui.'**
  String syncFoldersServerOnlyNothingHere(String name);

  /// No description provided for @syncFoldersChangeFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível mudar \"{name}\". {error}'**
  String syncFoldersChangeFailed(String name, String error);

  /// No description provided for @syncFoldersNotDownloadedTitle.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" não será mais baixada aqui'**
  String syncFoldersNotDownloadedTitle(String name);

  /// No description provided for @syncFoldersCopyStaysNotOnServer.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} arquivos dela só existem neste computador (ainda não chegaram ao servidor), por isso a cópia daqui fica.} =1{1 arquivo dela só existe neste computador (ainda não chegou ao servidor), por isso a cópia daqui fica.} other{{count} arquivos dela só existem neste computador (ainda não chegaram ao servidor), por isso a cópia daqui fica.}}'**
  String syncFoldersCopyStaysNotOnServer(int count);

  /// No description provided for @syncFoldersGotIt.
  ///
  /// In pt, this message translates to:
  /// **'Entendi'**
  String get syncFoldersGotIt;

  /// No description provided for @syncFoldersServerOnlyTitle.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" fica só no servidor'**
  String syncFoldersServerOnlyTitle(String name);

  /// No description provided for @syncFoldersFreeSpaceOffer.
  ///
  /// In pt, this message translates to:
  /// **'Ela não será mais baixada neste computador. A cópia que está aqui ({size}) já está toda no servidor — pode ser apagada deste computador para liberar espaço. Nada muda no servidor nem nos outros aparelhos.'**
  String syncFoldersFreeSpaceOffer(String size);

  /// No description provided for @syncFoldersKeepCopy.
  ///
  /// In pt, this message translates to:
  /// **'Manter a cópia'**
  String get syncFoldersKeepCopy;

  /// No description provided for @syncFoldersDeleteLocalCopy.
  ///
  /// In pt, this message translates to:
  /// **'Apagar a cópia daqui'**
  String get syncFoldersDeleteLocalCopy;

  /// No description provided for @syncFoldersFreed.
  ///
  /// In pt, this message translates to:
  /// **'{size} liberados. \"{name}\" continua no servidor.'**
  String syncFoldersFreed(String size, String name);

  /// No description provided for @syncFoldersDeleteLocalCopyFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível apagar a cópia de \"{name}\" — algum arquivo pode estar aberto em outro programa. Feche e tente de novo.'**
  String syncFoldersDeleteLocalCopyFailed(String name);

  /// No description provided for @syncFoldersUseLocalTitle.
  ///
  /// In pt, this message translates to:
  /// **'Usar arquivos locais nesta pasta?'**
  String get syncFoldersUseLocalTitle;

  /// No description provided for @syncFoldersUseVirtualTitle.
  ///
  /// In pt, this message translates to:
  /// **'Usar arquivos virtuais nesta pasta?'**
  String get syncFoldersUseVirtualTitle;

  /// No description provided for @syncFoldersUseLocalBody.
  ///
  /// In pt, this message translates to:
  /// **'Todos os arquivos de \"{name}\" serão baixados para este computador. Os marcadores \".fbsync\" somem.'**
  String syncFoldersUseLocalBody(String name);

  /// No description provided for @syncFoldersUseVirtualBody.
  ///
  /// In pt, this message translates to:
  /// **'O que já está neste computador continua aqui. Os arquivos que ainda não estão aparecem como \"nome.fbsync\", sem ocupar espaço, e são baixados quando você abre. Para liberar espaço, use \"Liberar espaço\" num arquivo ou subpasta da lista.'**
  String get syncFoldersUseVirtualBody;

  /// No description provided for @syncFoldersDownloadAll.
  ///
  /// In pt, this message translates to:
  /// **'Baixar todos'**
  String get syncFoldersDownloadAll;

  /// No description provided for @syncFoldersUseVirtual.
  ///
  /// In pt, this message translates to:
  /// **'Usar arquivos virtuais'**
  String get syncFoldersUseVirtual;

  /// No description provided for @syncFoldersDownloading.
  ///
  /// In pt, this message translates to:
  /// **'Baixando \"{name}\"…'**
  String syncFoldersDownloading(String name);

  /// No description provided for @syncFoldersPinned.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" fica sempre neste computador; baixando o que falta.'**
  String syncFoldersPinned(String name);

  /// No description provided for @syncFoldersUnpinned.
  ///
  /// In pt, this message translates to:
  /// **'O que já está aqui fica; arquivos novos de \"{name}\" só serão baixados quando você abrir.'**
  String syncFoldersUnpinned(String name);

  /// No description provided for @syncFoldersNothingHere.
  ///
  /// In pt, this message translates to:
  /// **'Nada de \"{name}\" estava neste computador.'**
  String syncFoldersNothingHere(String name);

  /// No description provided for @syncFoldersWentToServerTrash.
  ///
  /// In pt, this message translates to:
  /// **'Foram para a Lixeira do servidor.'**
  String get syncFoldersWentToServerTrash;

  /// No description provided for @syncFoldersFilesBack.
  ///
  /// In pt, this message translates to:
  /// **'Os arquivos voltaram a aparecer aqui.'**
  String get syncFoldersFilesBack;

  /// No description provided for @syncFoldersOneStayed.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" ficou: a cópia daqui ainda não chegou ao servidor.'**
  String syncFoldersOneStayed(String name);

  /// No description provided for @syncFoldersManyStayed.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} arquivos ficaram: a cópia daqui ainda não chegou ao servidor.} =1{1 arquivo ficou: a cópia daqui ainda não chegou ao servidor.} other{{count} arquivos ficaram: a cópia daqui ainda não chegou ao servidor.}}'**
  String syncFoldersManyStayed(int count);

  /// No description provided for @syncFoldersOpenFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível abrir a pasta. Ela fica em {path}.'**
  String syncFoldersOpenFailed(String path);

  /// No description provided for @syncFoldersTrashTitle.
  ///
  /// In pt, this message translates to:
  /// **'Mover \"{name}\" para a Lixeira?'**
  String syncFoldersTrashTitle(String name);

  /// No description provided for @syncFoldersTrashBody.
  ///
  /// In pt, this message translates to:
  /// **'Sai deste computador e dos outros aparelhos. Dá para restaurar da Lixeira quando quiser.'**
  String get syncFoldersTrashBody;

  /// No description provided for @syncFoldersMoveToTrash.
  ///
  /// In pt, this message translates to:
  /// **'Mover para a Lixeira'**
  String get syncFoldersMoveToTrash;

  /// No description provided for @syncFoldersDeleteFolderFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível excluir a pasta. {error}'**
  String syncFoldersDeleteFolderFailed(String error);

  /// No description provided for @syncFoldersDeleteFileFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível excluir o arquivo. {error}'**
  String syncFoldersDeleteFileFailed(String error);

  /// No description provided for @syncFoldersWentToTrash.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" foi para a Lixeira.'**
  String syncFoldersWentToTrash(String name);

  /// No description provided for @syncFoldersOpenTrash.
  ///
  /// In pt, this message translates to:
  /// **'Abrir Lixeira'**
  String get syncFoldersOpenTrash;

  /// No description provided for @syncFoldersRemoveTitle.
  ///
  /// In pt, this message translates to:
  /// **'Remover a pasta da sincronização?'**
  String get syncFoldersRemoveTitle;

  /// No description provided for @syncFoldersRemoveSharedBody.
  ///
  /// In pt, this message translates to:
  /// **'A pasta \"{path}\", de {owner}, para de ser sincronizada neste computador. Nenhum arquivo é apagado: ela continua nos seus arquivos no servidor, como pasta de {owner}.'**
  String syncFoldersRemoveSharedBody(String path, String owner);

  /// No description provided for @syncFoldersRemoveBody.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" sai da sincronização da sua conta — e com ela de todos os seus aparelhos, não só deste computador. Nenhum arquivo é apagado: a cópia daqui e a do servidor continuam onde estão, só param de se atualizar uma pela outra. Para que apenas este computador pare, use \"Parar de sincronizar neste computador\".'**
  String syncFoldersRemoveBody(String name);

  /// No description provided for @syncFoldersRemoveOnDemandBody.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" sai da sincronização da sua conta — e com ela de todos os seus aparelhos, não só deste computador. Nenhum arquivo é apagado: a cópia daqui e a do servidor continuam onde estão, só param de se atualizar uma pela outra. Para que apenas este computador pare, use \"Parar de sincronizar neste computador\". Os marcadores \".fbsync\" saem deste computador; o que já foi baixado fica.'**
  String syncFoldersRemoveOnDemandBody(String name);

  /// No description provided for @syncFoldersRemoveSync.
  ///
  /// In pt, this message translates to:
  /// **'Remover a pasta da sincronização'**
  String get syncFoldersRemoveSync;

  /// No description provided for @syncFoldersSyncsAgain.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" volta a sincronizar.'**
  String syncFoldersSyncsAgain(String name);

  /// No description provided for @syncFoldersNowIgnored.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" agora é ignorado.'**
  String syncFoldersNowIgnored(String name);

  /// No description provided for @syncFoldersUndo.
  ///
  /// In pt, this message translates to:
  /// **'Desfazer'**
  String get syncFoldersUndo;

  /// No description provided for @syncFoldersIgnoreNotSaved.
  ///
  /// In pt, this message translates to:
  /// **'Pasta criada, mas a lista de itens ignorados não foi salva. {error}'**
  String syncFoldersIgnoreNotSaved(String error);

  /// No description provided for @syncFoldersLocalInUse.
  ///
  /// In pt, this message translates to:
  /// **'Esta pasta do computador já sincroniza, ou está dentro ou em volta de uma que já sincroniza ({path}). Escolha outra.'**
  String syncFoldersLocalInUse(String path);

  /// No description provided for @syncFoldersCreateFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível criar a pasta. {error}'**
  String syncFoldersCreateFailed(String error);

  /// No description provided for @syncFoldersAdd.
  ///
  /// In pt, this message translates to:
  /// **'Sincronizar pasta'**
  String get syncFoldersAdd;

  /// No description provided for @syncFoldersAddTooltip.
  ///
  /// In pt, this message translates to:
  /// **'Sincronizar pasta (Ctrl+N)'**
  String get syncFoldersAddTooltip;

  /// No description provided for @syncFoldersPrepareFailed.
  ///
  /// In pt, this message translates to:
  /// **'A sincronização deste computador não conseguiu iniciar. Tente de novo; se continuar, feche e abra o app.'**
  String get syncFoldersPrepareFailed;

  /// No description provided for @syncFoldersLoadFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível carregar as pastas. {error}'**
  String syncFoldersLoadFailed(String error);

  /// No description provided for @syncFoldersEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Nenhuma pasta sincronizada neste computador ainda.\nEscolha uma pasta daqui e onde ela fica no servidor; a partir daí as duas se mantêm iguais sozinhas. O que já está na sua conta, em outro aparelho, fica em \"Outros aparelhos\".'**
  String get syncFoldersEmpty;

  /// No description provided for @syncFoldersEmptyAction.
  ///
  /// In pt, this message translates to:
  /// **'Escolher uma pasta para sincronizar'**
  String get syncFoldersEmptyAction;

  /// No description provided for @syncFoldersQuotaFull.
  ///
  /// In pt, this message translates to:
  /// **'Cota cheia: o que você adicionar ou alterar neste computador espera até haver espaço. Apagar continua funcionando — vai para a Lixeira; esvazie-a (aba Lixeira) para liberar espaço.'**
  String get syncFoldersQuotaFull;

  /// No description provided for @syncFoldersPendingDeletes.
  ///
  /// In pt, this message translates to:
  /// **'Você apagou {count} arquivos que estão só no servidor. Apagar também no servidor (vão para a Lixeira)?'**
  String syncFoldersPendingDeletes(String count);

  /// No description provided for @syncFoldersRestore.
  ///
  /// In pt, this message translates to:
  /// **'Restaurar'**
  String get syncFoldersRestore;

  /// No description provided for @syncFoldersDeleteOnServer.
  ///
  /// In pt, this message translates to:
  /// **'Apagar no servidor'**
  String get syncFoldersDeleteOnServer;

  /// No description provided for @syncFoldersChecking.
  ///
  /// In pt, this message translates to:
  /// **'Verificando…'**
  String get syncFoldersChecking;

  /// No description provided for @syncFoldersResumeAll.
  ///
  /// In pt, this message translates to:
  /// **'Retomar toda a sincronização'**
  String get syncFoldersResumeAll;

  /// No description provided for @syncFoldersPauseAll.
  ///
  /// In pt, this message translates to:
  /// **'Pausar toda a sincronização'**
  String get syncFoldersPauseAll;

  /// No description provided for @syncFoldersRefreshTooltip.
  ///
  /// In pt, this message translates to:
  /// **'Atualizar (F5)'**
  String get syncFoldersRefreshTooltip;

  /// No description provided for @syncFoldersOpenLocal.
  ///
  /// In pt, this message translates to:
  /// **'Abrir a pasta neste computador'**
  String get syncFoldersOpenLocal;

  /// No description provided for @syncFoldersMenuConflicts.
  ///
  /// In pt, this message translates to:
  /// **'Conflitos'**
  String get syncFoldersMenuConflicts;

  /// No description provided for @syncFoldersNone.
  ///
  /// In pt, this message translates to:
  /// **'nenhum'**
  String get syncFoldersNone;

  /// No description provided for @syncFoldersMenuErrors.
  ///
  /// In pt, this message translates to:
  /// **'Erros de sincronização'**
  String get syncFoldersMenuErrors;

  /// No description provided for @syncFoldersHasErrors.
  ///
  /// In pt, this message translates to:
  /// **'há erros'**
  String get syncFoldersHasErrors;

  /// No description provided for @syncFoldersMenuVersions.
  ///
  /// In pt, this message translates to:
  /// **'Versões anteriores'**
  String get syncFoldersMenuVersions;

  /// No description provided for @syncFoldersIgnoredItems.
  ///
  /// In pt, this message translates to:
  /// **'Itens ignorados'**
  String get syncFoldersIgnoredItems;

  /// No description provided for @syncFoldersUseLocal.
  ///
  /// In pt, this message translates to:
  /// **'Usar arquivos locais (baixar todos)'**
  String get syncFoldersUseLocal;

  /// No description provided for @syncFoldersResume.
  ///
  /// In pt, this message translates to:
  /// **'Retomar'**
  String get syncFoldersResume;

  /// No description provided for @syncFoldersPause.
  ///
  /// In pt, this message translates to:
  /// **'Pausar'**
  String get syncFoldersPause;

  /// No description provided for @syncFoldersStopHere.
  ///
  /// In pt, this message translates to:
  /// **'Parar de sincronizar neste computador'**
  String get syncFoldersStopHere;

  /// No description provided for @syncFoldersOnThisComputer.
  ///
  /// In pt, this message translates to:
  /// **'Neste computador'**
  String get syncFoldersOnThisComputer;

  /// No description provided for @syncFoldersOnServer.
  ///
  /// In pt, this message translates to:
  /// **'No servidor'**
  String get syncFoldersOnServer;

  /// No description provided for @syncFoldersCanEditHint.
  ///
  /// In pt, this message translates to:
  /// **'Você pode alterar os arquivos'**
  String get syncFoldersCanEditHint;

  /// No description provided for @syncFoldersReadOnlyHint.
  ///
  /// In pt, this message translates to:
  /// **'Alterações feitas neste computador não vão para o servidor'**
  String get syncFoldersReadOnlyHint;

  /// No description provided for @syncFoldersCanEditFrom.
  ///
  /// In pt, this message translates to:
  /// **'Pode editar · de {owner}'**
  String syncFoldersCanEditFrom(String owner);

  /// No description provided for @syncFoldersReadOnlyFrom.
  ///
  /// In pt, this message translates to:
  /// **'Só leitura · de {owner}'**
  String syncFoldersReadOnlyFrom(String owner);

  /// No description provided for @syncFoldersMode.
  ///
  /// In pt, this message translates to:
  /// **'Modo'**
  String get syncFoldersMode;

  /// No description provided for @syncFoldersVirtualHint.
  ///
  /// In pt, this message translates to:
  /// **'Só o que você abrir é baixado'**
  String get syncFoldersVirtualHint;

  /// No description provided for @syncFoldersVirtualFiles.
  ///
  /// In pt, this message translates to:
  /// **'Arquivos virtuais'**
  String get syncFoldersVirtualFiles;

  /// No description provided for @syncFoldersNotDownloadedHere.
  ///
  /// In pt, this message translates to:
  /// **'Não baixadas neste computador'**
  String get syncFoldersNotDownloadedHere;

  /// No description provided for @syncFoldersSubfoldersServerOnly.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} subpastas só no servidor} =1{1 subpasta só no servidor} other{{count} subpastas só no servidor}}'**
  String syncFoldersSubfoldersServerOnly(int count);

  /// No description provided for @syncFoldersIgnoreRules.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} regras em Itens ignorados} =1{1 regra em Itens ignorados} other{{count} regras em Itens ignorados}}'**
  String syncFoldersIgnoreRules(int count);

  /// No description provided for @syncFoldersSomeNotSynced.
  ///
  /// In pt, this message translates to:
  /// **'Alguns itens não sincronizam'**
  String get syncFoldersSomeNotSynced;

  /// No description provided for @syncFoldersSeeErrorDetails.
  ///
  /// In pt, this message translates to:
  /// **'Ver detalhes do erro'**
  String get syncFoldersSeeErrorDetails;

  /// No description provided for @syncFoldersResolveConflicts.
  ///
  /// In pt, this message translates to:
  /// **'Resolver conflitos'**
  String get syncFoldersResolveConflicts;

  /// No description provided for @syncFoldersProgress.
  ///
  /// In pt, this message translates to:
  /// **'Progresso da sincronização'**
  String get syncFoldersProgress;

  /// No description provided for @syncFoldersMoreOptions.
  ///
  /// In pt, this message translates to:
  /// **'Mais opções'**
  String get syncFoldersMoreOptions;

  /// No description provided for @syncFoldersTreeFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível listar os arquivos desta pasta. {error}'**
  String syncFoldersTreeFailed(String error);

  /// No description provided for @syncFoldersNoFiles.
  ///
  /// In pt, this message translates to:
  /// **'Nenhum arquivo aqui.'**
  String get syncFoldersNoFiles;

  /// No description provided for @syncFoldersAllIgnored.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =1{O único arquivo é ignorado} other{Todos os {count} arquivos são ignorados}}'**
  String syncFoldersAllIgnored(int count);

  /// No description provided for @syncFoldersSomeIgnored.
  ///
  /// In pt, this message translates to:
  /// **'{ignored} de {files} arquivos ignorados'**
  String syncFoldersSomeIgnored(String ignored, String files);

  /// No description provided for @syncFoldersManage.
  ///
  /// In pt, this message translates to:
  /// **'Gerenciar'**
  String get syncFoldersManage;

  /// No description provided for @syncFoldersRevealFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível abrir o gerenciador de arquivos.'**
  String get syncFoldersRevealFailed;

  /// No description provided for @syncFoldersNodeOptionsIgnored.
  ///
  /// In pt, this message translates to:
  /// **'Opções de {name} (ignorado)'**
  String syncFoldersNodeOptionsIgnored(String name);

  /// No description provided for @syncFoldersNodeOptions.
  ///
  /// In pt, this message translates to:
  /// **'Opções de {name}'**
  String syncFoldersNodeOptions(String name);

  /// No description provided for @syncFoldersDownloadHere.
  ///
  /// In pt, this message translates to:
  /// **'Baixar neste computador'**
  String get syncFoldersDownloadHere;

  /// No description provided for @syncFoldersUnpin.
  ///
  /// In pt, this message translates to:
  /// **'Deixar de manter sempre aqui'**
  String get syncFoldersUnpin;

  /// No description provided for @syncFoldersPin.
  ///
  /// In pt, this message translates to:
  /// **'Manter sempre neste computador'**
  String get syncFoldersPin;

  /// No description provided for @syncFoldersPinnedByParent.
  ///
  /// In pt, this message translates to:
  /// **'A pasta acima já fica sempre aqui'**
  String get syncFoldersPinnedByParent;

  /// No description provided for @syncFoldersUnpinHint.
  ///
  /// In pt, this message translates to:
  /// **'Volta a baixar só o que você abrir'**
  String get syncFoldersUnpinHint;

  /// No description provided for @syncFoldersPinHint.
  ///
  /// In pt, this message translates to:
  /// **'Baixa tudo e funciona sem internet'**
  String get syncFoldersPinHint;

  /// No description provided for @syncFoldersFreeSpace.
  ///
  /// In pt, this message translates to:
  /// **'Liberar espaço'**
  String get syncFoldersFreeSpace;

  /// No description provided for @syncFoldersFreeSpaceFolderHint.
  ///
  /// In pt, this message translates to:
  /// **'Os arquivos viram virtuais; abrem com dois cliques'**
  String get syncFoldersFreeSpaceFolderHint;

  /// No description provided for @syncFoldersFreeSpaceFileHint.
  ///
  /// In pt, this message translates to:
  /// **'Vira arquivo virtual; abre com dois cliques'**
  String get syncFoldersFreeSpaceFileHint;

  /// No description provided for @syncFoldersDontDownloadHere.
  ///
  /// In pt, this message translates to:
  /// **'Não baixar neste computador'**
  String get syncFoldersDontDownloadHere;

  /// No description provided for @syncFoldersExcludedByParent.
  ///
  /// In pt, this message translates to:
  /// **'A pasta acima já está só no servidor'**
  String get syncFoldersExcludedByParent;

  /// No description provided for @syncFoldersDownloadHereHint.
  ///
  /// In pt, this message translates to:
  /// **'Volta a ficar neste computador'**
  String get syncFoldersDownloadHereHint;

  /// No description provided for @syncFoldersDontDownloadHereHint.
  ///
  /// In pt, this message translates to:
  /// **'Continua no servidor e nos outros aparelhos'**
  String get syncFoldersDontDownloadHereHint;

  /// No description provided for @syncFoldersReveal.
  ///
  /// In pt, this message translates to:
  /// **'Mostrar na pasta'**
  String get syncFoldersReveal;

  /// No description provided for @syncFoldersOnAllDevices.
  ///
  /// In pt, this message translates to:
  /// **'Em todos os aparelhos'**
  String get syncFoldersOnAllDevices;

  /// No description provided for @syncFoldersUnignore.
  ///
  /// In pt, this message translates to:
  /// **'Voltar a sincronizar'**
  String get syncFoldersUnignore;

  /// No description provided for @syncFoldersIgnore.
  ///
  /// In pt, this message translates to:
  /// **'Ignorar'**
  String get syncFoldersIgnore;

  /// No description provided for @syncFoldersUnignoreHint.
  ///
  /// In pt, this message translates to:
  /// **'Volta a sincronizar em todos os aparelhos'**
  String get syncFoldersUnignoreHint;

  /// No description provided for @syncFoldersIgnoreHint.
  ///
  /// In pt, this message translates to:
  /// **'Não sincroniza em nenhum aparelho'**
  String get syncFoldersIgnoreHint;

  /// No description provided for @syncFoldersAlwaysHere.
  ///
  /// In pt, this message translates to:
  /// **'Sempre neste computador'**
  String get syncFoldersAlwaysHere;

  /// No description provided for @syncFoldersServerOnly.
  ///
  /// In pt, this message translates to:
  /// **'Só no servidor'**
  String get syncFoldersServerOnly;

  /// No description provided for @syncFoldersIgnored.
  ///
  /// In pt, this message translates to:
  /// **'Ignorado'**
  String get syncFoldersIgnored;

  /// No description provided for @syncFoldersIgnoreHelp.
  ///
  /// In pt, this message translates to:
  /// **'Um item por linha. Exemplos: *.tmp ignora todo arquivo .tmp; node_modules deixa de fora essa pasta onde ela estiver.'**
  String get syncFoldersIgnoreHelp;

  /// No description provided for @syncFoldersSave.
  ///
  /// In pt, this message translates to:
  /// **'Salvar'**
  String get syncFoldersSave;

  /// No description provided for @syncFoldersStopHereTitle.
  ///
  /// In pt, this message translates to:
  /// **'Parar de sincronizar neste computador?'**
  String get syncFoldersStopHereTitle;

  /// No description provided for @syncFoldersStopHereBody.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" deixa de sincronizar neste computador e volta para a lista de pastas que estão em outros aparelhos. Nenhum arquivo é apagado — nem os que já estão aqui, nem os do servidor, nem nos seus outros aparelhos.'**
  String syncFoldersStopHereBody(String name);

  /// No description provided for @syncFoldersStopHereOnDemandBody.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" deixa de sincronizar neste computador e volta para a lista de pastas que estão em outros aparelhos. Nenhum arquivo é apagado — nem os que já estão aqui, nem os do servidor, nem nos seus outros aparelhos. Os marcadores \".fbsync\" saem deste computador; o que já foi baixado fica.'**
  String syncFoldersStopHereOnDemandBody(String name);

  /// No description provided for @syncFoldersStopHereConfirm.
  ///
  /// In pt, this message translates to:
  /// **'Parar aqui'**
  String get syncFoldersStopHereConfirm;

  /// No description provided for @syncFoldersStopHereDone.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" não sincroniza mais neste computador.'**
  String syncFoldersStopHereDone(String name);

  /// No description provided for @syncFoldersNoneHereYet.
  ///
  /// In pt, this message translates to:
  /// **'Nenhuma pasta sincronizada neste computador ainda.'**
  String get syncFoldersNoneHereYet;

  /// No description provided for @syncFoldersStoppedHere.
  ///
  /// In pt, this message translates to:
  /// **'Parada neste computador: {reason}'**
  String syncFoldersStoppedHere(String reason);

  /// No description provided for @stateIdle.
  ///
  /// In pt, this message translates to:
  /// **'Em dia'**
  String get stateIdle;

  /// No description provided for @stateScanning.
  ///
  /// In pt, this message translates to:
  /// **'Verificando alterações'**
  String get stateScanning;

  /// No description provided for @stateScanWaiting.
  ///
  /// In pt, this message translates to:
  /// **'Aguardando verificação'**
  String get stateScanWaiting;

  /// No description provided for @stateSyncPreparing.
  ///
  /// In pt, this message translates to:
  /// **'Preparando sincronização'**
  String get stateSyncPreparing;

  /// No description provided for @stateSyncWaiting.
  ///
  /// In pt, this message translates to:
  /// **'Aguardando sincronização'**
  String get stateSyncWaiting;

  /// No description provided for @stateSyncing.
  ///
  /// In pt, this message translates to:
  /// **'Sincronizando'**
  String get stateSyncing;

  /// No description provided for @stateError.
  ///
  /// In pt, this message translates to:
  /// **'Erro'**
  String get stateError;

  /// No description provided for @stateDiskMissing.
  ///
  /// In pt, this message translates to:
  /// **'Disco ausente'**
  String get stateDiskMissing;

  /// No description provided for @stateQuotaFull.
  ///
  /// In pt, this message translates to:
  /// **'Cota cheia'**
  String get stateQuotaFull;

  /// No description provided for @statePaused.
  ///
  /// In pt, this message translates to:
  /// **'Pausada'**
  String get statePaused;

  /// No description provided for @stateFileErrors.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} arquivos com erro} =1{1 arquivo com erro} other{{count} arquivos com erro}}'**
  String stateFileErrors(int count);

  /// No description provided for @stateConflicts.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} conflitos} =1{1 conflito} other{{count} conflitos}}'**
  String stateConflicts(int count);

  /// No description provided for @stateChecking.
  ///
  /// In pt, this message translates to:
  /// **'Verificando estado…'**
  String get stateChecking;

  /// No description provided for @stateUnavailable.
  ///
  /// In pt, this message translates to:
  /// **'Estado indisponível'**
  String get stateUnavailable;

  /// No description provided for @stateServerUnreachable.
  ///
  /// In pt, this message translates to:
  /// **'Sem conexão com o servidor'**
  String get stateServerUnreachable;

  /// No description provided for @panelShowDetails.
  ///
  /// In pt, this message translates to:
  /// **'Ver detalhes'**
  String get panelShowDetails;

  /// No description provided for @panelHideDetails.
  ///
  /// In pt, this message translates to:
  /// **'Ocultar detalhes'**
  String get panelHideDetails;

  /// No description provided for @updateBannerLater.
  ///
  /// In pt, this message translates to:
  /// **'Depois'**
  String get updateBannerLater;

  /// No description provided for @updateBannerDownloading.
  ///
  /// In pt, this message translates to:
  /// **'Baixando a versão {version}…'**
  String updateBannerDownloading(String version);

  /// No description provided for @updateBannerDownloadingPct.
  ///
  /// In pt, this message translates to:
  /// **'Baixando a versão {version}… {percent}%'**
  String updateBannerDownloadingPct(String version, int percent);

  /// No description provided for @updateBannerInstalling.
  ///
  /// In pt, this message translates to:
  /// **'Instalando a versão {version}. O app fecha e abre sozinho na versão nova.'**
  String updateBannerInstalling(String version);

  /// No description provided for @updateBannerInstalled.
  ///
  /// In pt, this message translates to:
  /// **'Versão {version} instalada. Reinicie o app para usar.'**
  String updateBannerInstalled(String version);

  /// No description provided for @updateBannerRestartNow.
  ///
  /// In pt, this message translates to:
  /// **'Reiniciar agora'**
  String get updateBannerRestartNow;

  /// No description provided for @updateBannerAvailable.
  ///
  /// In pt, this message translates to:
  /// **'Nova versão {version} disponível.'**
  String updateBannerAvailable(String version);

  /// No description provided for @updateBannerUpdate.
  ///
  /// In pt, this message translates to:
  /// **'Atualizar'**
  String get updateBannerUpdate;

  /// No description provided for @shellSyncFolder.
  ///
  /// In pt, this message translates to:
  /// **'Sincronizar pasta'**
  String get shellSyncFolder;

  /// No description provided for @shellSyncFolderTooltip.
  ///
  /// In pt, this message translates to:
  /// **'Sincronizar pasta (Ctrl+N)'**
  String get shellSyncFolderTooltip;

  /// No description provided for @shellTabSync.
  ///
  /// In pt, this message translates to:
  /// **'Sincronização'**
  String get shellTabSync;

  /// No description provided for @shellTabActivity.
  ///
  /// In pt, this message translates to:
  /// **'Atividade'**
  String get shellTabActivity;

  /// No description provided for @shellTabTrash.
  ///
  /// In pt, this message translates to:
  /// **'Lixeira'**
  String get shellTabTrash;

  /// No description provided for @shellTabAccount.
  ///
  /// In pt, this message translates to:
  /// **'Conta'**
  String get shellTabAccount;

  /// No description provided for @loginWrongCredentials.
  ///
  /// In pt, this message translates to:
  /// **'Usuário ou senha incorretos.'**
  String get loginWrongCredentials;

  /// No description provided for @loginCannotConnect.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível conectar. Confira o endereço digitado e a sua conexão.'**
  String get loginCannotConnect;

  /// No description provided for @loginNotThisServer.
  ///
  /// In pt, this message translates to:
  /// **'Não há um File Browser Sync nesse endereço. Confira se ele está certo.'**
  String get loginNotThisServer;

  /// No description provided for @loginSubtitle.
  ///
  /// In pt, this message translates to:
  /// **'Acesse e sincronize seus arquivos'**
  String get loginSubtitle;

  /// No description provided for @loginServer.
  ///
  /// In pt, this message translates to:
  /// **'Endereço do servidor'**
  String get loginServer;

  /// No description provided for @loginServerHint.
  ///
  /// In pt, this message translates to:
  /// **'https://nuvem.minhacasa.com'**
  String get loginServerHint;

  /// No description provided for @loginUser.
  ///
  /// In pt, this message translates to:
  /// **'Usuário'**
  String get loginUser;

  /// No description provided for @loginPassword.
  ///
  /// In pt, this message translates to:
  /// **'Senha'**
  String get loginPassword;

  /// No description provided for @loginShowPassword.
  ///
  /// In pt, this message translates to:
  /// **'Mostrar senha'**
  String get loginShowPassword;

  /// No description provided for @loginHidePassword.
  ///
  /// In pt, this message translates to:
  /// **'Ocultar senha'**
  String get loginHidePassword;

  /// No description provided for @loginRequired.
  ///
  /// In pt, this message translates to:
  /// **'Obrigatório'**
  String get loginRequired;

  /// No description provided for @loginRemember.
  ///
  /// In pt, this message translates to:
  /// **'Permanecer conectado'**
  String get loginRemember;

  /// No description provided for @loginSubmit.
  ///
  /// In pt, this message translates to:
  /// **'Entrar'**
  String get loginSubmit;

  /// No description provided for @loginOpeningSession.
  ///
  /// In pt, this message translates to:
  /// **'Abrindo sua sessão…'**
  String get loginOpeningSession;

  /// No description provided for @loginOpeningAt.
  ///
  /// In pt, this message translates to:
  /// **'em {server}'**
  String loginOpeningAt(String server);

  /// No description provided for @loginServerSlow.
  ///
  /// In pt, this message translates to:
  /// **'O servidor está demorando para responder.'**
  String get loginServerSlow;

  /// No description provided for @loginRestoreUnreachable.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível conectar a {server}. Sua sessão continua salva.'**
  String loginRestoreUnreachable(String server);

  /// No description provided for @accountLogoutTitle.
  ///
  /// In pt, this message translates to:
  /// **'Sair da conta?'**
  String get accountLogoutTitle;

  /// No description provided for @accountLogoutBody.
  ///
  /// In pt, this message translates to:
  /// **'A sincronização deste computador para até você entrar de novo. Nenhum arquivo é apagado, aqui nem no servidor.'**
  String get accountLogoutBody;

  /// No description provided for @accountLogout.
  ///
  /// In pt, this message translates to:
  /// **'Sair da conta'**
  String get accountLogout;

  /// No description provided for @accountQuitTitle.
  ///
  /// In pt, this message translates to:
  /// **'Fechar o File Browser Sync?'**
  String get accountQuitTitle;

  /// No description provided for @accountQuitBody.
  ///
  /// In pt, this message translates to:
  /// **'A sincronização deste computador para até você abrir o app de novo. Para só esconder a janela e continuar sincronizando, feche a janela pelo ×.'**
  String get accountQuitBody;

  /// No description provided for @accountAutostartFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível mudar \"Iniciar com o sistema\". {error}'**
  String accountAutostartFailed(String error);

  /// No description provided for @accountEngineTitle.
  ///
  /// In pt, this message translates to:
  /// **'Sincronização neste computador'**
  String get accountEngineTitle;

  /// No description provided for @accountEngineStatus.
  ///
  /// In pt, this message translates to:
  /// **'Situação'**
  String get accountEngineStatus;

  /// No description provided for @accountEngineNotStarted.
  ///
  /// In pt, this message translates to:
  /// **'Não iniciou'**
  String get accountEngineNotStarted;

  /// No description provided for @accountEngineActive.
  ///
  /// In pt, this message translates to:
  /// **'Ativa'**
  String get accountEngineActive;

  /// No description provided for @accountEngineStarting.
  ///
  /// In pt, this message translates to:
  /// **'Iniciando…'**
  String get accountEngineStarting;

  /// No description provided for @accountEngineFailedHelp.
  ///
  /// In pt, this message translates to:
  /// **'A sincronização deste computador não conseguiu iniciar. Feche e abra o app de novo; se continuar, os detalhes técnicos abaixo ajudam no diagnóstico.'**
  String get accountEngineFailedHelp;

  /// No description provided for @accountDevicesLoadFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível carregar os dispositivos'**
  String get accountDevicesLoadFailed;

  /// No description provided for @accountDevicesEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Nenhum dispositivo pareado ainda.'**
  String get accountDevicesEmpty;

  /// No description provided for @accountThisComputer.
  ///
  /// In pt, this message translates to:
  /// **'{name} (este computador)'**
  String accountThisComputer(String name);

  /// No description provided for @accountDevicePairedOn.
  ///
  /// In pt, this message translates to:
  /// **'Pareado em {date}'**
  String accountDevicePairedOn(String date);

  /// No description provided for @accountDevicesTitle.
  ///
  /// In pt, this message translates to:
  /// **'Dispositivos pareados'**
  String get accountDevicesTitle;

  /// No description provided for @accountDevicesAndroidNote.
  ///
  /// In pt, this message translates to:
  /// **'O app Android envia e baixa arquivos direto pelo servidor, por isso não aparece nesta lista.'**
  String get accountDevicesAndroidNote;

  /// No description provided for @accountSpaceTitle.
  ///
  /// In pt, this message translates to:
  /// **'Espaço'**
  String get accountSpaceTitle;

  /// No description provided for @accountQuotaFullHelp.
  ///
  /// In pt, this message translates to:
  /// **'Com a cota cheia, o que você adicionar ou alterar nas pastas espera até haver espaço; apagar continua funcionando. Para liberar, apague o que não precisa e esvazie a Lixeira (aba Lixeira).'**
  String get accountQuotaFullHelp;

  /// No description provided for @accountRetentionTitle.
  ///
  /// In pt, this message translates to:
  /// **'Versões antigas e lixeira'**
  String get accountRetentionTitle;

  /// No description provided for @accountRetentionUsage.
  ///
  /// In pt, this message translates to:
  /// **'{usage} {count, plural, =0{{count} arquivos apagados} =1{1 arquivo apagado} other{{count} arquivos apagados}} na lixeira. Definido pelo administrador.'**
  String accountRetentionUsage(String usage, int count);

  /// No description provided for @accountTechnicalDetails.
  ///
  /// In pt, this message translates to:
  /// **'Detalhes técnicos'**
  String get accountTechnicalDetails;

  /// No description provided for @accountDeviceId.
  ///
  /// In pt, this message translates to:
  /// **'Identificador deste computador'**
  String get accountDeviceId;

  /// No description provided for @accountStartError.
  ///
  /// In pt, this message translates to:
  /// **'Erro ao iniciar'**
  String get accountStartError;

  /// No description provided for @newFolderPickLocalTitle.
  ///
  /// In pt, this message translates to:
  /// **'Escolha a pasta deste computador'**
  String get newFolderPickLocalTitle;

  /// No description provided for @newFolderServerSize.
  ///
  /// In pt, this message translates to:
  /// **'A pasta no servidor tem {size} em {count, plural, =0{{count} arquivos} =1{1 arquivo} other{{count} arquivos}}.'**
  String newFolderServerSize(String size, int count);

  /// No description provided for @newFolderServerSizePartial.
  ///
  /// In pt, this message translates to:
  /// **'A pasta no servidor tem mais de {size} (mais de {count, plural, =0{{count} arquivos} =1{1 arquivo} other{{count} arquivos}}).'**
  String newFolderServerSizePartial(String size, int count);

  /// No description provided for @newFolderHintEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Digite o nome da pasta: se já existir aí, é usada; senão, é criada.'**
  String get newFolderHintEmpty;

  /// No description provided for @newFolderHintChecking.
  ///
  /// In pt, this message translates to:
  /// **'Verificando no servidor…'**
  String get newFolderHintChecking;

  /// No description provided for @newFolderHintExists.
  ///
  /// In pt, this message translates to:
  /// **'Pasta existente no servidor: o conteúdo dos dois lados será juntado.'**
  String get newFolderHintExists;

  /// No description provided for @newFolderHintWillCreate.
  ///
  /// In pt, this message translates to:
  /// **'Será criada no servidor.'**
  String get newFolderHintWillCreate;

  /// No description provided for @newFolderHintIsFile.
  ///
  /// In pt, this message translates to:
  /// **'Já existe um arquivo com esse nome no servidor.'**
  String get newFolderHintIsFile;

  /// No description provided for @newFolderHintHoldsSynced.
  ///
  /// In pt, this message translates to:
  /// **'Já há uma pasta sincronizada dentro desta. Escolha outro nome.'**
  String get newFolderHintHoldsSynced;

  /// No description provided for @newFolderHintSynced.
  ///
  /// In pt, this message translates to:
  /// **'Essa pasta (ou uma pasta dentro dela) já está sincronizada.'**
  String get newFolderHintSynced;

  /// No description provided for @newFolderIntro.
  ///
  /// In pt, this message translates to:
  /// **'A pasta deste computador e a do servidor passam a ter o mesmo conteúdo, e cada mudança vai sozinha para o outro lado.'**
  String get newFolderIntro;

  /// No description provided for @newFolderOnThisComputer.
  ///
  /// In pt, this message translates to:
  /// **'Neste computador'**
  String get newFolderOnThisComputer;

  /// No description provided for @newFolderChooseLocal.
  ///
  /// In pt, this message translates to:
  /// **'Escolher pasta…'**
  String get newFolderChooseLocal;

  /// No description provided for @newFolderChangeLocal.
  ///
  /// In pt, this message translates to:
  /// **'Trocar…'**
  String get newFolderChangeLocal;

  /// No description provided for @newFolderNoLocal.
  ///
  /// In pt, this message translates to:
  /// **'Nenhuma pasta escolhida'**
  String get newFolderNoLocal;

  /// No description provided for @newFolderOnServer.
  ///
  /// In pt, this message translates to:
  /// **'No servidor'**
  String get newFolderOnServer;

  /// No description provided for @newFolderServerFolder.
  ///
  /// In pt, this message translates to:
  /// **'Nome da pasta no servidor'**
  String get newFolderServerFolder;

  /// No description provided for @newFolderServerFolderHint.
  ///
  /// In pt, this message translates to:
  /// **'ex: Projetos'**
  String get newFolderServerFolderHint;

  /// No description provided for @newFolderServerLocation.
  ///
  /// In pt, this message translates to:
  /// **'Local no servidor'**
  String get newFolderServerLocation;

  /// No description provided for @newFolderServerIn.
  ///
  /// In pt, this message translates to:
  /// **'Local: {place}'**
  String newFolderServerIn(String place);

  /// No description provided for @newFolderServerRoot.
  ///
  /// In pt, this message translates to:
  /// **'seus arquivos (raiz)'**
  String get newFolderServerRoot;

  /// No description provided for @newFolderBrowse.
  ///
  /// In pt, this message translates to:
  /// **'Escolher local…'**
  String get newFolderBrowse;

  /// No description provided for @newFolderMode.
  ///
  /// In pt, this message translates to:
  /// **'Modo'**
  String get newFolderMode;

  /// No description provided for @newFolderThisDevice.
  ///
  /// In pt, this message translates to:
  /// **'computador'**
  String get newFolderThisDevice;

  /// No description provided for @newFolderFilesHere.
  ///
  /// In pt, this message translates to:
  /// **'Arquivos neste computador'**
  String get newFolderFilesHere;

  /// No description provided for @newFolderLocalFiles.
  ///
  /// In pt, this message translates to:
  /// **'Arquivos locais'**
  String get newFolderLocalFiles;

  /// No description provided for @newFolderVirtualFiles.
  ///
  /// In pt, this message translates to:
  /// **'Arquivos virtuais'**
  String get newFolderVirtualFiles;

  /// No description provided for @newFolderVirtualHelp.
  ///
  /// In pt, this message translates to:
  /// **'Os arquivos aparecem aqui sem ocupar espaço (como \"nome.fbsync\") e são baixados quando você abre um deles com dois cliques. O que você criar ou abrir aqui sincroniza normalmente.'**
  String get newFolderVirtualHelp;

  /// No description provided for @newFolderLocalHelp.
  ///
  /// In pt, this message translates to:
  /// **'Todos os arquivos da pasta são baixados para este computador e funcionam sem internet.'**
  String get newFolderLocalHelp;

  /// No description provided for @newFolderAdvanced.
  ///
  /// In pt, this message translates to:
  /// **'Opções avançadas'**
  String get newFolderAdvanced;

  /// No description provided for @newFolderLabel.
  ///
  /// In pt, this message translates to:
  /// **'Nome na lista'**
  String get newFolderLabel;

  /// No description provided for @newFolderLabelHelp.
  ///
  /// In pt, this message translates to:
  /// **'Como a pasta aparece na lista do app. Por padrão, o mesmo nome da pasta no servidor.'**
  String get newFolderLabelHelp;

  /// No description provided for @newFolderIgnored.
  ///
  /// In pt, this message translates to:
  /// **'Itens ignorados (opcional)'**
  String get newFolderIgnored;

  /// No description provided for @newFolderIgnoredHelp.
  ///
  /// In pt, this message translates to:
  /// **'Um item por linha. Exemplos: *.tmp ignora todo arquivo .tmp; node_modules deixa de fora essa pasta onde ela estiver. Dá para mudar depois pelo menu ⋮ da pasta.'**
  String get newFolderIgnoredHelp;

  /// No description provided for @newFolderMissingLocal.
  ///
  /// In pt, this message translates to:
  /// **'Falta escolher a pasta deste computador.'**
  String get newFolderMissingLocal;

  /// No description provided for @newFolderMissingServer.
  ///
  /// In pt, this message translates to:
  /// **'Falta escolher a pasta no servidor.'**
  String get newFolderMissingServer;

  /// No description provided for @newFolderSubmit.
  ///
  /// In pt, this message translates to:
  /// **'Sincronizar'**
  String get newFolderSubmit;

  /// No description provided for @newFolderNameEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Digite um nome para a pasta.'**
  String get newFolderNameEmpty;

  /// No description provided for @newFolderNameSlash.
  ///
  /// In pt, this message translates to:
  /// **'O nome não pode ter \"/\".'**
  String get newFolderNameSlash;

  /// No description provided for @pickerHome.
  ///
  /// In pt, this message translates to:
  /// **'Início'**
  String get pickerHome;

  /// No description provided for @pickerEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Nenhuma pasta aqui dentro.'**
  String get pickerEmpty;

  /// No description provided for @pickerSharedCanEdit.
  ///
  /// In pt, this message translates to:
  /// **'Compartilhada por {owner} · Pode editar'**
  String pickerSharedCanEdit(String owner);

  /// No description provided for @pickerSharedCanView.
  ///
  /// In pt, this message translates to:
  /// **'Compartilhada por {owner} · Pode ver'**
  String pickerSharedCanView(String owner);

  /// No description provided for @pickerAlreadySynced.
  ///
  /// In pt, this message translates to:
  /// **'Já sincronizada'**
  String get pickerAlreadySynced;

  /// No description provided for @pickerNewFolderName.
  ///
  /// In pt, this message translates to:
  /// **'Nome da nova pasta'**
  String get pickerNewFolderName;

  /// No description provided for @pickerCreate.
  ///
  /// In pt, this message translates to:
  /// **'Criar'**
  String get pickerCreate;

  /// No description provided for @pickerNewFolderHere.
  ///
  /// In pt, this message translates to:
  /// **'Nova pasta aqui'**
  String get pickerNewFolderHere;

  /// No description provided for @pickerThisSynced.
  ///
  /// In pt, this message translates to:
  /// **'Esta pasta já está sincronizada: não dá para criar outra sincronização dentro dela.'**
  String get pickerThisSynced;

  /// No description provided for @pickerUseThis.
  ///
  /// In pt, this message translates to:
  /// **'Usar esta pasta'**
  String get pickerUseThis;

  /// No description provided for @pickerUse.
  ///
  /// In pt, this message translates to:
  /// **'Usar \"{name}\"'**
  String pickerUse(String name);

  /// No description provided for @otherDevicesTitle.
  ///
  /// In pt, this message translates to:
  /// **'Na sua conta, em outros aparelhos'**
  String get otherDevicesTitle;

  /// No description provided for @otherDevicesLoadFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível listar as pastas da sua conta. {error}'**
  String otherDevicesLoadFailed(String error);

  /// No description provided for @otherDevicesPickFolder.
  ///
  /// In pt, this message translates to:
  /// **'Escolha onde guardar \"{name}\" neste computador.'**
  String otherDevicesPickFolder(String name);

  /// No description provided for @otherDevicesDone.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" agora sincroniza neste computador.'**
  String otherDevicesDone(String name);

  /// No description provided for @otherDevicesFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível sincronizar \"{name}\" neste computador. {error}'**
  String otherDevicesFailed(String name, String error);

  /// No description provided for @otherDevicesAdoptTitle.
  ///
  /// In pt, this message translates to:
  /// **'Sincronizar \"{name}\" neste computador'**
  String otherDevicesAdoptTitle(String name);

  /// No description provided for @otherDevicesAdoptLocalHint.
  ///
  /// In pt, this message translates to:
  /// **'Caminho da pasta neste computador'**
  String get otherDevicesAdoptLocalHint;

  /// No description provided for @otherDevicesAdoptLocalMissing.
  ///
  /// In pt, this message translates to:
  /// **'Essa pasta não existe neste computador.'**
  String get otherDevicesAdoptLocalMissing;

  /// No description provided for @otherDevicesAdoptSubmit.
  ///
  /// In pt, this message translates to:
  /// **'Sincronizar aqui'**
  String get otherDevicesAdoptSubmit;

  /// No description provided for @accountAppVersion.
  ///
  /// In pt, this message translates to:
  /// **'Versão do app'**
  String get accountAppVersion;

  /// No description provided for @loginPlainHttpWarning.
  ///
  /// In pt, this message translates to:
  /// **'Sem criptografia: a senha atravessaria a internet aberta. Use https://.'**
  String get loginPlainHttpWarning;

  /// No description provided for @pickFolderUnavailable.
  ///
  /// In pt, this message translates to:
  /// **'O seletor de pastas deste sistema não abriu. Digite o caminho da pasta:'**
  String get pickFolderUnavailable;

  /// No description provided for @pickFolderUse.
  ///
  /// In pt, this message translates to:
  /// **'Usar esta pasta'**
  String get pickFolderUse;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'pt'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'pt':
      return AppLocalizationsPt();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
