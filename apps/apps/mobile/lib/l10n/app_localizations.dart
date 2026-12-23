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

  /// No description provided for @bgFailureTitle.
  ///
  /// In pt, this message translates to:
  /// **'A sincronização não está acontecendo'**
  String get bgFailureTitle;

  /// No description provided for @bgFailureBody.
  ///
  /// In pt, this message translates to:
  /// **'As últimas {count} tentativas falharam. Abra o app para entrar de novo ou conferir o servidor.'**
  String bgFailureBody(int count);

  /// No description provided for @bgFailureBodyWithReason.
  ///
  /// In pt, this message translates to:
  /// **'As últimas {count} tentativas falharam. Último erro: {reason}'**
  String bgFailureBodyWithReason(int count, String reason);

  /// No description provided for @bgChannelName.
  ///
  /// In pt, this message translates to:
  /// **'Problemas na sincronização'**
  String get bgChannelName;

  /// No description provided for @bgChannelDescription.
  ///
  /// In pt, this message translates to:
  /// **'Avisa quando a sincronização em segundo plano falha seguidamente.'**
  String get bgChannelDescription;

  /// No description provided for @engineFolderMissing.
  ///
  /// In pt, this message translates to:
  /// **'Pasta local não encontrada.'**
  String get engineFolderMissing;

  /// No description provided for @engineServerReadFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível ler a pasta no servidor: {error}'**
  String engineServerReadFailed(String error);

  /// No description provided for @engineCaseClash.
  ///
  /// In pt, this message translates to:
  /// **'Nomes que só mudam em maiúsculas e minúsculas não cabem juntos no celular: {names}. Renomeie um deles.'**
  String engineCaseClash(String names);

  /// No description provided for @engineStorageChanged.
  ///
  /// In pt, this message translates to:
  /// **'A pasta do celular não é a mesma que sincronizava aqui: pode ser outro cartão SD, ou ela foi apagada e criada de novo. Nada foi alterado. Se é a pasta certa, toque em ⋮, Parar de sincronizar neste celular, e escolha a pasta outra vez em Outros aparelhos.'**
  String get engineStorageChanged;

  /// No description provided for @commonCancel.
  ///
  /// In pt, this message translates to:
  /// **'Cancelar'**
  String get commonCancel;

  /// No description provided for @commonRetry.
  ///
  /// In pt, this message translates to:
  /// **'Tentar de novo'**
  String get commonRetry;

  /// No description provided for @commonBack.
  ///
  /// In pt, this message translates to:
  /// **'Voltar'**
  String get commonBack;

  /// No description provided for @commonOptions.
  ///
  /// In pt, this message translates to:
  /// **'Opções'**
  String get commonOptions;

  /// No description provided for @commonNotNow.
  ///
  /// In pt, this message translates to:
  /// **'Agora não'**
  String get commonNotNow;

  /// No description provided for @commonContinue.
  ///
  /// In pt, this message translates to:
  /// **'Continuar'**
  String get commonContinue;

  /// No description provided for @commonOpen.
  ///
  /// In pt, this message translates to:
  /// **'Abrir'**
  String get commonOpen;

  /// No description provided for @commonRefresh.
  ///
  /// In pt, this message translates to:
  /// **'Atualizar'**
  String get commonRefresh;

  /// No description provided for @commonAllow.
  ///
  /// In pt, this message translates to:
  /// **'Permitir'**
  String get commonAllow;

  /// No description provided for @drawerOpen.
  ///
  /// In pt, this message translates to:
  /// **'Abrir menu'**
  String get drawerOpen;

  /// No description provided for @navFiles.
  ///
  /// In pt, this message translates to:
  /// **'Arquivos'**
  String get navFiles;

  /// No description provided for @navServerFiles.
  ///
  /// In pt, this message translates to:
  /// **'Arquivos do servidor'**
  String get navServerFiles;

  /// No description provided for @navTrash.
  ///
  /// In pt, this message translates to:
  /// **'Lixeira'**
  String get navTrash;

  /// No description provided for @navSync.
  ///
  /// In pt, this message translates to:
  /// **'Outros aparelhos'**
  String get navSync;

  /// No description provided for @navAccount.
  ///
  /// In pt, this message translates to:
  /// **'Minha conta'**
  String get navAccount;

  /// No description provided for @accountTitle.
  ///
  /// In pt, this message translates to:
  /// **'Minha conta'**
  String get accountTitle;

  /// No description provided for @accountLogout.
  ///
  /// In pt, this message translates to:
  /// **'Sair da conta'**
  String get accountLogout;

  /// No description provided for @accountLogoutTitle.
  ///
  /// In pt, this message translates to:
  /// **'Sair da conta?'**
  String get accountLogoutTitle;

  /// No description provided for @accountLogoutMessage.
  ///
  /// In pt, this message translates to:
  /// **'Você sai da conta \"{username}\" neste celular. O backup de fotos e as pastas sincronizadas param até você entrar de novo.'**
  String accountLogoutMessage(String username);

  /// No description provided for @accountLogoutConfirm.
  ///
  /// In pt, this message translates to:
  /// **'Sair'**
  String get accountLogoutConfirm;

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

  /// No description provided for @filesRoot.
  ///
  /// In pt, this message translates to:
  /// **'Arquivos do servidor'**
  String get filesRoot;

  /// No description provided for @filesOpening.
  ///
  /// In pt, this message translates to:
  /// **'Abrindo {name}'**
  String filesOpening(String name);

  /// No description provided for @filesNoAppToOpen.
  ///
  /// In pt, this message translates to:
  /// **'Nenhum app deste celular abre \"{name}\".'**
  String filesNoAppToOpen(String name);

  /// No description provided for @filesCannotOpen.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível abrir \"{name}\".'**
  String filesCannotOpen(String name);

  /// No description provided for @filesCannotDownload.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível baixar \"{name}\". {error}'**
  String filesCannotDownload(String name, String error);

  /// No description provided for @filesLoadFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível abrir esta pasta. {error}'**
  String filesLoadFailed(String error);

  /// No description provided for @filesEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Esta pasta está vazia.'**
  String get filesEmpty;

  /// No description provided for @filesSharedBy.
  ///
  /// In pt, this message translates to:
  /// **'Compartilhada por {owner}'**
  String filesSharedBy(String owner);

  /// No description provided for @filesChangedHere.
  ///
  /// In pt, this message translates to:
  /// **'Você alterou \"{name}\" neste celular.'**
  String filesChangedHere(String name);

  /// No description provided for @filesChangedHereHint.
  ///
  /// In pt, this message translates to:
  /// **'A cópia aberta aqui é temporária. Sem enviar, a alteração não chega ao servidor nem aos seus outros aparelhos.'**
  String get filesChangedHereHint;

  /// No description provided for @filesSendBack.
  ///
  /// In pt, this message translates to:
  /// **'Enviar ao servidor'**
  String get filesSendBack;

  /// No description provided for @filesSendBackDone.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" foi atualizado no servidor.'**
  String filesSendBackDone(String name);

  /// No description provided for @filesSendBackFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível enviar \"{name}\". {error}'**
  String filesSendBackFailed(String name, String error);

  /// No description provided for @shareOneBody.
  ///
  /// In pt, this message translates to:
  /// **'{owner} compartilhou “{name}” com você.'**
  String shareOneBody(String owner, String name);

  /// No description provided for @shareManyBody.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} itens novos foram compartilhados com você.} =1{1 item novo foi compartilhado com você.} other{{count} itens novos foram compartilhados com você.}}'**
  String shareManyBody(int count);

  /// No description provided for @shareOpen.
  ///
  /// In pt, this message translates to:
  /// **'Ver'**
  String get shareOpen;

  /// No description provided for @ignoredTitle.
  ///
  /// In pt, this message translates to:
  /// **'Itens ignorados'**
  String get ignoredTitle;

  /// No description provided for @ignoredAdvanced.
  ///
  /// In pt, this message translates to:
  /// **'Opções avançadas'**
  String get ignoredAdvanced;

  /// No description provided for @ignoredHelp.
  ///
  /// In pt, this message translates to:
  /// **'Um item por linha. Exemplos: *.tmp ignora todo arquivo .tmp; node_modules deixa de fora essa pasta onde ela estiver. Vale para a pasta em todos os aparelhos. Nada é apagado: o que for ignorado só para de sincronizar.'**
  String get ignoredHelp;

  /// No description provided for @ignoredLabel.
  ///
  /// In pt, this message translates to:
  /// **'Itens ignorados'**
  String get ignoredLabel;

  /// No description provided for @ignoredBadLine.
  ///
  /// In pt, this message translates to:
  /// **'O celular não entende esta linha: {line}'**
  String ignoredBadLine(String line);

  /// No description provided for @ignoredSave.
  ///
  /// In pt, this message translates to:
  /// **'Salvar'**
  String get ignoredSave;

  /// No description provided for @ignoreUnsupported.
  ///
  /// In pt, this message translates to:
  /// **'A linha \"{line}\" de Itens ignorados não funciona no celular, então esta pasta não sincroniza aqui até ela ser mudada. Nada foi enviado nem apagado.'**
  String ignoreUnsupported(String line);

  /// No description provided for @conflictsTitle.
  ///
  /// In pt, this message translates to:
  /// **'Conflitos'**
  String get conflictsTitle;

  /// No description provided for @conflictsIntro.
  ///
  /// In pt, this message translates to:
  /// **'O mesmo arquivo foi alterado em dois lugares antes de sincronizar, então as duas versões foram guardadas. Escolha com qual ficar.'**
  String get conflictsIntro;

  /// No description provided for @conflictsEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Nenhum conflito nesta pasta.'**
  String get conflictsEmpty;

  /// No description provided for @conflictsCurrent.
  ///
  /// In pt, this message translates to:
  /// **'Versão atual'**
  String get conflictsCurrent;

  /// No description provided for @conflictsCopy.
  ///
  /// In pt, this message translates to:
  /// **'Cópia em conflito'**
  String get conflictsCopy;

  /// No description provided for @conflictsMissing.
  ///
  /// In pt, this message translates to:
  /// **'O arquivo original não existe mais.'**
  String get conflictsMissing;

  /// No description provided for @conflictsUnreadable.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível ler a cópia.'**
  String get conflictsUnreadable;

  /// No description provided for @conflictsSide.
  ///
  /// In pt, this message translates to:
  /// **'Alterado em {date} · {size}'**
  String conflictsSide(String date, String size);

  /// No description provided for @conflictsKeepCurrent.
  ///
  /// In pt, this message translates to:
  /// **'Ficar com a atual'**
  String get conflictsKeepCurrent;

  /// No description provided for @conflictsKeepCopy.
  ///
  /// In pt, this message translates to:
  /// **'Ficar com a cópia'**
  String get conflictsKeepCopy;

  /// No description provided for @conflictsKeepCurrentTitle.
  ///
  /// In pt, this message translates to:
  /// **'Ficar com a versão atual?'**
  String get conflictsKeepCurrentTitle;

  /// No description provided for @conflictsKeepCopyTitle.
  ///
  /// In pt, this message translates to:
  /// **'Ficar com a cópia em conflito?'**
  String get conflictsKeepCopyTitle;

  /// No description provided for @conflictsKeepCurrentMessage.
  ///
  /// In pt, this message translates to:
  /// **'A cópia em conflito de \"{name}\" sai da pasta e fica guardada em Versões antigas. A versão atual continua como está.'**
  String conflictsKeepCurrentMessage(String name);

  /// No description provided for @conflictsKeepCopyMessage.
  ///
  /// In pt, this message translates to:
  /// **'A cópia em conflito passa a ser a versão atual de \"{name}\". A versão atual de agora fica guardada em Versões antigas.'**
  String conflictsKeepCopyMessage(String name);

  /// No description provided for @conflictsResolved.
  ///
  /// In pt, this message translates to:
  /// **'Conflito de \"{name}\" resolvido.'**
  String conflictsResolved(String name);

  /// No description provided for @versionsTitle.
  ///
  /// In pt, this message translates to:
  /// **'Versões antigas'**
  String get versionsTitle;

  /// No description provided for @versionsEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Nenhuma versão antiga nesta pasta. Elas aparecem quando um arquivo é alterado ou apagado.'**
  String get versionsEmpty;

  /// No description provided for @versionsSearch.
  ///
  /// In pt, this message translates to:
  /// **'Procurar por nome'**
  String get versionsSearch;

  /// No description provided for @versionsNoMatch.
  ///
  /// In pt, this message translates to:
  /// **'Nenhum arquivo com esse nome.'**
  String get versionsNoMatch;

  /// No description provided for @versionsCount.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} versões} =1{1 versão} other{{count} versões}}'**
  String versionsCount(int count);

  /// No description provided for @versionsDeleted.
  ///
  /// In pt, this message translates to:
  /// **'apagado da pasta'**
  String get versionsDeleted;

  /// No description provided for @versionsRestoreTitle.
  ///
  /// In pt, this message translates to:
  /// **'Restaurar esta versão?'**
  String get versionsRestoreTitle;

  /// No description provided for @versionsRestoreMessage.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" volta a ser como era em {date}. O conteúdo de agora fica guardado como versão antiga.'**
  String versionsRestoreMessage(String name, String date);

  /// No description provided for @versionsRestored.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" restaurado.'**
  String versionsRestored(String name);

  /// No description provided for @loginSubtitle.
  ///
  /// In pt, this message translates to:
  /// **'Entre com a conta do seu servidor.'**
  String get loginSubtitle;

  /// No description provided for @loginServerLabel.
  ///
  /// In pt, this message translates to:
  /// **'Endereço do servidor'**
  String get loginServerLabel;

  /// No description provided for @loginServerRequired.
  ///
  /// In pt, this message translates to:
  /// **'Informe o endereço do servidor.'**
  String get loginServerRequired;

  /// No description provided for @loginUserLabel.
  ///
  /// In pt, this message translates to:
  /// **'Usuário'**
  String get loginUserLabel;

  /// No description provided for @loginUserRequired.
  ///
  /// In pt, this message translates to:
  /// **'Informe o usuário.'**
  String get loginUserRequired;

  /// No description provided for @loginPasswordLabel.
  ///
  /// In pt, this message translates to:
  /// **'Senha'**
  String get loginPasswordLabel;

  /// No description provided for @loginShowPassword.
  ///
  /// In pt, this message translates to:
  /// **'Mostrar senha'**
  String get loginShowPassword;

  /// No description provided for @loginHidePassword.
  ///
  /// In pt, this message translates to:
  /// **'Esconder senha'**
  String get loginHidePassword;

  /// No description provided for @loginPasswordRequired.
  ///
  /// In pt, this message translates to:
  /// **'Informe a senha.'**
  String get loginPasswordRequired;

  /// No description provided for @loginSubmit.
  ///
  /// In pt, this message translates to:
  /// **'Entrar'**
  String get loginSubmit;

  /// No description provided for @loginBadCredentials.
  ///
  /// In pt, this message translates to:
  /// **'Usuário ou senha incorretos.'**
  String get loginBadCredentials;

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

  /// No description provided for @loginOpening.
  ///
  /// In pt, this message translates to:
  /// **'Abrindo sua sessão…'**
  String get loginOpening;

  /// No description provided for @loginOpeningAt.
  ///
  /// In pt, this message translates to:
  /// **'em {server}'**
  String loginOpeningAt(String server);

  /// No description provided for @loginSlowServer.
  ///
  /// In pt, this message translates to:
  /// **'O servidor está demorando para responder.'**
  String get loginSlowServer;

  /// No description provided for @loginReopenHint.
  ///
  /// In pt, this message translates to:
  /// **'Confira a rede. Enquanto isso, o backup em segundo plano continua tentando sozinho.'**
  String get loginReopenHint;

  /// No description provided for @loginOtherAccount.
  ///
  /// In pt, this message translates to:
  /// **'Entrar com outra conta'**
  String get loginOtherAccount;

  /// No description provided for @sessionReopenFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível conectar a {server}. Sua sessão continua salva.'**
  String sessionReopenFailed(String server);

  /// No description provided for @loginPlainHttpWarning.
  ///
  /// In pt, this message translates to:
  /// **'Sem criptografia: a senha atravessaria a internet aberta. Use https://.'**
  String get loginPlainHttpWarning;

  /// No description provided for @phoneTitle.
  ///
  /// In pt, this message translates to:
  /// **'Arquivos'**
  String get phoneTitle;

  /// No description provided for @phoneEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Nenhuma pasta sincronizada neste celular ainda.\n\nO que você sincronizar aqui fica disponível mesmo sem internet. As pastas da sua conta que não estão aqui ficam em Outros aparelhos.'**
  String get phoneEmpty;

  /// No description provided for @phoneFolderEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Nenhum arquivo nesta pasta, neste celular.'**
  String get phoneFolderEmpty;

  /// No description provided for @phoneFolderLoadFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível ler esta pasta do celular. {error}'**
  String phoneFolderLoadFailed(String error);

  /// No description provided for @phoneNeedsAccess.
  ///
  /// In pt, this message translates to:
  /// **'Para mostrar os arquivos desta pasta, o app precisa do acesso a todos os arquivos do celular.'**
  String get phoneNeedsAccess;

  /// No description provided for @phoneOpenFolder.
  ///
  /// In pt, this message translates to:
  /// **'Abrir \"{name}\" neste celular'**
  String phoneOpenFolder(String name);

  /// No description provided for @phoneStopHere.
  ///
  /// In pt, this message translates to:
  /// **'Parar de sincronizar neste celular'**
  String get phoneStopHere;

  /// No description provided for @phoneStopHereTitle.
  ///
  /// In pt, this message translates to:
  /// **'Parar de sincronizar neste celular?'**
  String get phoneStopHereTitle;

  /// No description provided for @phoneStopHereMessage.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" deixa de sincronizar neste celular e volta para Outros aparelhos. Nenhum arquivo é apagado — nem os que já estão aqui, nem os do servidor, nem nos seus outros aparelhos.'**
  String phoneStopHereMessage(String name);

  /// No description provided for @phoneStopHereConfirm.
  ///
  /// In pt, this message translates to:
  /// **'Parar aqui'**
  String get phoneStopHereConfirm;

  /// No description provided for @phoneStopHereDone.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" não sincroniza mais neste celular.'**
  String phoneStopHereDone(String name);

  /// No description provided for @phoneRemoveFromServer.
  ///
  /// In pt, this message translates to:
  /// **'Remover a pasta da sincronização'**
  String get phoneRemoveFromServer;

  /// No description provided for @phoneItemOptions.
  ///
  /// In pt, this message translates to:
  /// **'Opções de \"{name}\"'**
  String phoneItemOptions(String name);

  /// No description provided for @phoneRename.
  ///
  /// In pt, this message translates to:
  /// **'Renomear'**
  String get phoneRename;

  /// No description provided for @phoneNewName.
  ///
  /// In pt, this message translates to:
  /// **'Novo nome'**
  String get phoneNewName;

  /// No description provided for @phoneRenameInvalid.
  ///
  /// In pt, this message translates to:
  /// **'Use um nome sem \"/\" e que não comece com ponto.'**
  String get phoneRenameInvalid;

  /// No description provided for @phoneRenameExists.
  ///
  /// In pt, this message translates to:
  /// **'Já existe \"{name}\" aqui.'**
  String phoneRenameExists(String name);

  /// No description provided for @phoneDelete.
  ///
  /// In pt, this message translates to:
  /// **'Excluir'**
  String get phoneDelete;

  /// No description provided for @phoneDeleteTitle.
  ///
  /// In pt, this message translates to:
  /// **'Excluir \"{name}\"?'**
  String phoneDeleteTitle(String name);

  /// No description provided for @phoneDeleteFileMessage.
  ///
  /// In pt, this message translates to:
  /// **'Sai deste celular e do servidor, onde fica na Lixeira.'**
  String get phoneDeleteFileMessage;

  /// No description provided for @phoneDeleteFolderMessage.
  ///
  /// In pt, this message translates to:
  /// **'A pasta sai deste celular com tudo o que tem dentro, e do servidor também, onde os arquivos ficam na Lixeira.'**
  String get phoneDeleteFolderMessage;

  /// No description provided for @phoneActionFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível: {name}'**
  String phoneActionFailed(String name);

  /// No description provided for @phoneNestedTitle.
  ///
  /// In pt, this message translates to:
  /// **'Esta pasta já sincroniza'**
  String get phoneNestedTitle;

  /// No description provided for @phoneNestedMessage.
  ///
  /// In pt, this message translates to:
  /// **'Ela fica dentro de \"{name}\" (ou contém essa pasta), que já sincroniza neste celular. Tudo o que está nela já vai para o servidor por \"{name}\". Duas sincronizações na mesma pasta mandariam cada arquivo para dois lugares, e uma exclusão voltaria pela outra.'**
  String phoneNestedMessage(String name);

  /// No description provided for @phoneNestedOk.
  ///
  /// In pt, this message translates to:
  /// **'Entendi'**
  String get phoneNestedOk;

  /// No description provided for @phoneAdd.
  ///
  /// In pt, this message translates to:
  /// **'Adicionar'**
  String get phoneAdd;

  /// No description provided for @phoneNewFolder.
  ///
  /// In pt, this message translates to:
  /// **'Nova pasta'**
  String get phoneNewFolder;

  /// No description provided for @phoneNewFile.
  ///
  /// In pt, this message translates to:
  /// **'Novo arquivo'**
  String get phoneNewFile;

  /// No description provided for @phoneNewFileDefault.
  ///
  /// In pt, this message translates to:
  /// **'Novo arquivo.txt'**
  String get phoneNewFileDefault;

  /// No description provided for @phoneCreate.
  ///
  /// In pt, this message translates to:
  /// **'Criar'**
  String get phoneCreate;

  /// No description provided for @phoneCopying.
  ///
  /// In pt, this message translates to:
  /// **'Copiando para a pasta…'**
  String get phoneCopying;

  /// No description provided for @phoneCopyFiles.
  ///
  /// In pt, this message translates to:
  /// **'Copiar arquivos para cá'**
  String get phoneCopyFiles;

  /// No description provided for @phoneCopyFolder.
  ///
  /// In pt, this message translates to:
  /// **'Copiar uma pasta para cá'**
  String get phoneCopyFolder;

  /// No description provided for @phoneCopyHint.
  ///
  /// In pt, this message translates to:
  /// **'Uma cópia — o original fica onde está. Vai para o servidor na sincronização.'**
  String get phoneCopyHint;

  /// No description provided for @phoneCopied.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} itens copiados} =1{1 item copiado} other{{count} itens copiados}}. Sincronizando…'**
  String phoneCopied(int count);

  /// No description provided for @phoneCopyIntoItself.
  ///
  /// In pt, this message translates to:
  /// **'Não dá para copiar uma pasta para dentro dela mesma.'**
  String get phoneCopyIntoItself;

  /// No description provided for @phoneName.
  ///
  /// In pt, this message translates to:
  /// **'Nome'**
  String get phoneName;

  /// No description provided for @syncTitle.
  ///
  /// In pt, this message translates to:
  /// **'Outros aparelhos'**
  String get syncTitle;

  /// No description provided for @syncAllNow.
  ///
  /// In pt, this message translates to:
  /// **'Sincronizar tudo agora'**
  String get syncAllNow;

  /// No description provided for @syncNewFolder.
  ///
  /// In pt, this message translates to:
  /// **'Nova pasta'**
  String get syncNewFolder;

  /// No description provided for @syncNewFolderTooltip.
  ///
  /// In pt, this message translates to:
  /// **'Sincronizar uma pasta deste celular'**
  String get syncNewFolderTooltip;

  /// No description provided for @syncLoadFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível carregar as pastas. {error}'**
  String syncLoadFailed(String error);

  /// No description provided for @syncFolderResult.
  ///
  /// In pt, this message translates to:
  /// **'{name}: {result}'**
  String syncFolderResult(String name, String result);

  /// No description provided for @syncFolderDenied.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\": {reason}'**
  String syncFolderDenied(String name, String reason);

  /// No description provided for @syncFolderFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível sincronizar \"{name}\". {error}'**
  String syncFolderFailed(String name, String error);

  /// No description provided for @syncAllFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível sincronizar. {error}'**
  String syncAllFailed(String error);

  /// No description provided for @syncAllDoneNothing.
  ///
  /// In pt, this message translates to:
  /// **'Sincronização concluída. Já estava tudo em dia.'**
  String get syncAllDoneNothing;

  /// No description provided for @syncAllDone.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{Sincronização concluída: {count} arquivos.} =1{Sincronização concluída: 1 arquivo.} other{Sincronização concluída: {count} arquivos.}}'**
  String syncAllDone(int count);

  /// No description provided for @syncSummaryNothing.
  ///
  /// In pt, this message translates to:
  /// **'já estava tudo em dia.'**
  String get syncSummaryNothing;

  /// No description provided for @syncSummaryUploaded.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} enviados} =1{1 enviado} other{{count} enviados}}'**
  String syncSummaryUploaded(int count);

  /// No description provided for @syncSummaryDownloaded.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} recebidos} =1{1 recebido} other{{count} recebidos}}'**
  String syncSummaryDownloaded(int count);

  /// No description provided for @syncSummaryDeletedLocally.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} removidos no celular} =1{1 removido no celular} other{{count} removidos no celular}}'**
  String syncSummaryDeletedLocally(int count);

  /// No description provided for @syncSummaryDeletedRemotely.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} removidos no servidor} =1{1 removido no servidor} other{{count} removidos no servidor}}'**
  String syncSummaryDeletedRemotely(int count);

  /// No description provided for @syncSummaryConflicts.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} conflitos} =1{1 conflito} other{{count} conflitos}}'**
  String syncSummaryConflicts(int count);

  /// No description provided for @syncSummaryFailed.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} falhas} =1{1 falha} other{{count} falhas}}'**
  String syncSummaryFailed(int count);

  /// No description provided for @syncPauseFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível pausar \"{name}\". {error}'**
  String syncPauseFailed(String name, String error);

  /// No description provided for @syncResumeFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível retomar \"{name}\". {error}'**
  String syncResumeFailed(String name, String error);

  /// No description provided for @syncStopTitle.
  ///
  /// In pt, this message translates to:
  /// **'Parar de sincronizar?'**
  String get syncStopTitle;

  /// No description provided for @syncStopMessage.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" deixa de ser sincronizada. Nenhum arquivo é apagado, nem neste celular nem no servidor.'**
  String syncStopMessage(String name);

  /// No description provided for @syncStop.
  ///
  /// In pt, this message translates to:
  /// **'Parar de sincronizar'**
  String get syncStop;

  /// No description provided for @syncStopFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível parar de sincronizar \"{name}\". {error}'**
  String syncStopFailed(String name, String error);

  /// No description provided for @syncPickFolderTitle.
  ///
  /// In pt, this message translates to:
  /// **'Escolha a pasta do celular para sincronizar'**
  String get syncPickFolderTitle;

  /// No description provided for @syncCreateFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível criar a pasta. {error}'**
  String syncCreateFailed(String error);

  /// No description provided for @syncInternalStorage.
  ///
  /// In pt, this message translates to:
  /// **'Armazenamento interno'**
  String get syncInternalStorage;

  /// No description provided for @syncInProgress.
  ///
  /// In pt, this message translates to:
  /// **'Sincronizando…'**
  String get syncInProgress;

  /// No description provided for @syncSharedBy.
  ///
  /// In pt, this message translates to:
  /// **'Compartilhada por {owner}'**
  String syncSharedBy(String owner);

  /// No description provided for @syncNowTooltip.
  ///
  /// In pt, this message translates to:
  /// **'Sincronizar \"{name}\" agora'**
  String syncNowTooltip(String name);

  /// No description provided for @syncMoreOptionsFor.
  ///
  /// In pt, this message translates to:
  /// **'Mais opções de \"{name}\"'**
  String syncMoreOptionsFor(String name);

  /// No description provided for @syncResume.
  ///
  /// In pt, this message translates to:
  /// **'Retomar'**
  String get syncResume;

  /// No description provided for @syncPause.
  ///
  /// In pt, this message translates to:
  /// **'Pausar'**
  String get syncPause;

  /// No description provided for @syncOpenTrash.
  ///
  /// In pt, this message translates to:
  /// **'Abrir Lixeira'**
  String get syncOpenTrash;

  /// No description provided for @syncNewFolderTitle.
  ///
  /// In pt, this message translates to:
  /// **'Nova pasta sincronizada'**
  String get syncNewFolderTitle;

  /// No description provided for @syncOnPhone.
  ///
  /// In pt, this message translates to:
  /// **'No celular'**
  String get syncOnPhone;

  /// No description provided for @syncNameLabel.
  ///
  /// In pt, this message translates to:
  /// **'Nome'**
  String get syncNameLabel;

  /// No description provided for @syncServerFolderLabel.
  ///
  /// In pt, this message translates to:
  /// **'Pasta no servidor'**
  String get syncServerFolderLabel;

  /// No description provided for @syncServerFolderHint.
  ///
  /// In pt, this message translates to:
  /// **'Escolher…'**
  String get syncServerFolderHint;

  /// No description provided for @syncModeLabel.
  ///
  /// In pt, this message translates to:
  /// **'Modo'**
  String get syncModeLabel;

  /// No description provided for @syncCreate.
  ///
  /// In pt, this message translates to:
  /// **'Criar'**
  String get syncCreate;

  /// No description provided for @syncDeviceWord.
  ///
  /// In pt, this message translates to:
  /// **'celular'**
  String get syncDeviceWord;

  /// No description provided for @statusDiskMissing.
  ///
  /// In pt, this message translates to:
  /// **'Disco ausente'**
  String get statusDiskMissing;

  /// No description provided for @statusPaused.
  ///
  /// In pt, this message translates to:
  /// **'Pausada'**
  String get statusPaused;

  /// No description provided for @statusWaitingFirst.
  ///
  /// In pt, this message translates to:
  /// **'Aguardando a primeira sincronização'**
  String get statusWaitingFirst;

  /// No description provided for @statusLastFailed.
  ///
  /// In pt, this message translates to:
  /// **'Erro na última sincronização'**
  String get statusLastFailed;

  /// No description provided for @statusUpToDate.
  ///
  /// In pt, this message translates to:
  /// **'Em dia'**
  String get statusUpToDate;

  /// No description provided for @updateAvailable.
  ///
  /// In pt, this message translates to:
  /// **'Nova versão {version} disponível.'**
  String updateAvailable(String version);

  /// No description provided for @updateInstallerFailed.
  ///
  /// In pt, this message translates to:
  /// **'O instalador não abriu: {message}'**
  String updateInstallerFailed(String message);

  /// No description provided for @updateDownloadFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível baixar. {error}'**
  String updateDownloadFailed(String error);

  /// No description provided for @updateAction.
  ///
  /// In pt, this message translates to:
  /// **'Atualizar'**
  String get updateAction;

  /// No description provided for @storageAccessTitle.
  ///
  /// In pt, this message translates to:
  /// **'Permitir acesso às pastas'**
  String get storageAccessTitle;

  /// No description provided for @storageAccessMessage.
  ///
  /// In pt, this message translates to:
  /// **'Para sincronizar uma pasta do celular — inclusive a da câmera — o Android pede a permissão \"Acesso a todos os arquivos\".\n\nNa tela que vai abrir, ligue a opção para o File Browser Sync e volte para o app.'**
  String get storageAccessMessage;

  /// No description provided for @storageAccessOpenSettings.
  ///
  /// In pt, this message translates to:
  /// **'Abrir ajustes'**
  String get storageAccessOpenSettings;

  /// No description provided for @storageAccessDenied.
  ///
  /// In pt, this message translates to:
  /// **'Sem permissão para ler a pasta do celular. Permita \"Acesso a todos os arquivos\" para o File Browser Sync nos ajustes do Android.'**
  String get storageAccessDenied;

  /// No description provided for @syncHereDone.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" agora sincroniza neste celular.'**
  String syncHereDone(String name);

  /// No description provided for @syncHereFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível sincronizar \"{name}\" neste celular. {error}'**
  String syncHereFailed(String name, String error);

  /// No description provided for @syncHerePickFolder.
  ///
  /// In pt, this message translates to:
  /// **'Escolha onde guardar \"{name}\" neste celular.'**
  String syncHerePickFolder(String name);

  /// No description provided for @syncHereMeasuring.
  ///
  /// In pt, this message translates to:
  /// **'Vendo o tamanho no servidor…'**
  String get syncHereMeasuring;

  /// No description provided for @syncHereServerSize.
  ///
  /// In pt, this message translates to:
  /// **'São {size} em {count, plural, =0{{count} arquivos} =1{1 arquivo} other{{count} arquivos}}, e tudo isso vai ser baixado para este celular.'**
  String syncHereServerSize(String size, int count);

  /// No description provided for @syncHereServerSizePartial.
  ///
  /// In pt, this message translates to:
  /// **'São mais de {size} (mais de {count, plural, =0{{count} arquivos} =1{1 arquivo} other{{count} arquivos}}), e tudo isso vai ser baixado para este celular.'**
  String syncHereServerSizePartial(String size, int count);

  /// No description provided for @syncResumeDone.
  ///
  /// In pt, this message translates to:
  /// **'Sincronização de \"{name}\" retomada: {count, plural, =0{{count} arquivos já estavam} =1{1 arquivo já estava} other{{count} arquivos já estavam}} em dia. Nada foi apagado.'**
  String syncResumeDone(String name, int count);

  /// No description provided for @syncResumeChecked.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =0{{count} arquivos serão conferidos} =1{1 arquivo será conferido} other{{count} arquivos serão conferidos}}.'**
  String syncResumeChecked(int count);

  /// No description provided for @syncScanning.
  ///
  /// In pt, this message translates to:
  /// **'Procurando pastas que já sincronizavam neste celular…'**
  String get syncScanning;

  /// No description provided for @syncResumeHere.
  ///
  /// In pt, this message translates to:
  /// **'Retomar aqui'**
  String get syncResumeHere;

  /// No description provided for @syncFoundHere.
  ///
  /// In pt, this message translates to:
  /// **'Já sincronizava aqui: {path}'**
  String syncFoundHere(String path);

  /// No description provided for @syncFolderInUseTitle.
  ///
  /// In pt, this message translates to:
  /// **'Esta pasta do celular já está em uso'**
  String get syncFolderInUseTitle;

  /// No description provided for @syncFolderInUseMessage.
  ///
  /// In pt, this message translates to:
  /// **'Ela já sincroniza com \"{other}\". Duas sincronizações na mesma pasta podem misturar e duplicar arquivos.'**
  String syncFolderInUseMessage(String other);

  /// No description provided for @syncFolderOtherName.
  ///
  /// In pt, this message translates to:
  /// **'outra pasta da sua conta'**
  String get syncFolderOtherName;

  /// No description provided for @syncMarkedForOtherTitle.
  ///
  /// In pt, this message translates to:
  /// **'Esta pasta é de outra sincronização'**
  String get syncMarkedForOtherTitle;

  /// No description provided for @syncMarkedForOtherMessage.
  ///
  /// In pt, this message translates to:
  /// **'Ela já foi sincronizada com \"{other}\". Continuar vai misturar as duas.'**
  String syncMarkedForOtherMessage(String other);

  /// No description provided for @syncOtherServerTitle.
  ///
  /// In pt, this message translates to:
  /// **'Esta pasta veio de outro servidor'**
  String get syncOtherServerTitle;

  /// No description provided for @syncOtherServerMessage.
  ///
  /// In pt, this message translates to:
  /// **'Ela foi sincronizada com {server}. Continuar começa do zero, sem aproveitar o que já está aqui.'**
  String syncOtherServerMessage(String server);

  /// No description provided for @syncLinkAnyway.
  ///
  /// In pt, this message translates to:
  /// **'Usar mesmo assim'**
  String get syncLinkAnyway;

  /// No description provided for @statusWaitingConnection.
  ///
  /// In pt, this message translates to:
  /// **'Aguardando conexão'**
  String get statusWaitingConnection;

  /// No description provided for @syncOffline.
  ///
  /// In pt, this message translates to:
  /// **'Sem conexão com o servidor. A sincronização continua quando ela voltar.'**
  String get syncOffline;

  /// No description provided for @syncAllProblem.
  ///
  /// In pt, this message translates to:
  /// **'Não sincronizou tudo em: {folders}. {reason}'**
  String syncAllProblem(String folders, String reason);

  /// No description provided for @activityQueued.
  ///
  /// In pt, this message translates to:
  /// **'Na fila'**
  String get activityQueued;

  /// No description provided for @activityUploading.
  ///
  /// In pt, this message translates to:
  /// **'Enviando {file}'**
  String activityUploading(String file);

  /// No description provided for @activityDownloading.
  ///
  /// In pt, this message translates to:
  /// **'Recebendo {file}'**
  String activityDownloading(String file);

  /// No description provided for @activityAmount.
  ///
  /// In pt, this message translates to:
  /// **'{done} de {total}'**
  String activityAmount(String done, String total);

  /// No description provided for @transferChannel.
  ///
  /// In pt, this message translates to:
  /// **'Sincronização em andamento'**
  String get transferChannel;

  /// No description provided for @updateDownloading.
  ///
  /// In pt, this message translates to:
  /// **'Baixando a versão {version}…'**
  String updateDownloading(String version);

  /// No description provided for @updateDownloadingPct.
  ///
  /// In pt, this message translates to:
  /// **'Baixando a versão {version}… {percent}%'**
  String updateDownloadingPct(String version, int percent);

  /// No description provided for @transferDoneTitle.
  ///
  /// In pt, this message translates to:
  /// **'Sincronização concluída'**
  String get transferDoneTitle;

  /// No description provided for @transferDoneSent.
  ///
  /// In pt, this message translates to:
  /// **'Enviado: {name}'**
  String transferDoneSent(String name);

  /// No description provided for @transferDoneReceived.
  ///
  /// In pt, this message translates to:
  /// **'Recebido: {name}'**
  String transferDoneReceived(String name);

  /// No description provided for @transferDoneMany.
  ///
  /// In pt, this message translates to:
  /// **'{count} arquivos sincronizados'**
  String transferDoneMany(int count);

  /// No description provided for @syncServerFolderNew.
  ///
  /// In pt, this message translates to:
  /// **'Será criada no servidor.'**
  String get syncServerFolderNew;

  /// No description provided for @syncServerFolderExists.
  ///
  /// In pt, this message translates to:
  /// **'Já existe no servidor: o conteúdo dos dois lados será juntado.'**
  String get syncServerFolderExists;

  /// No description provided for @phoneOnServer.
  ///
  /// In pt, this message translates to:
  /// **'No servidor: {path}'**
  String phoneOnServer(String path);

  /// No description provided for @pickTitle.
  ///
  /// In pt, this message translates to:
  /// **'Escolha a pasta no servidor'**
  String get pickTitle;

  /// No description provided for @pickEmpty.
  ///
  /// In pt, this message translates to:
  /// **'Nenhuma pasta aqui dentro.'**
  String get pickEmpty;

  /// No description provided for @pickAlreadySynced.
  ///
  /// In pt, this message translates to:
  /// **'Já sincronizada'**
  String get pickAlreadySynced;

  /// No description provided for @pickNewFolder.
  ///
  /// In pt, this message translates to:
  /// **'Nova pasta aqui'**
  String get pickNewFolder;

  /// No description provided for @pickUse.
  ///
  /// In pt, this message translates to:
  /// **'Usar \"{name}\"'**
  String pickUse(String name);

  /// No description provided for @pickUseName.
  ///
  /// In pt, this message translates to:
  /// **'Usar este nome'**
  String get pickUseName;

  /// No description provided for @pickInsideSynced.
  ///
  /// In pt, this message translates to:
  /// **'Esta pasta já é sincronizada. Escolha outra.'**
  String get pickInsideSynced;

  /// No description provided for @pickHoldsSynced.
  ///
  /// In pt, this message translates to:
  /// **'Já há uma pasta sincronizada aqui dentro. Dá para criar uma nova ao lado dela.'**
  String get pickHoldsSynced;

  /// No description provided for @pickNameInvalid.
  ///
  /// In pt, this message translates to:
  /// **'O nome não pode ter \"/\" nem começar com ponto.'**
  String get pickNameInvalid;

  /// No description provided for @pickNameTaken.
  ///
  /// In pt, this message translates to:
  /// **'Já existe algo com esse nome aqui. Para usar uma pasta que já existe, volte e abra ela.'**
  String get pickNameTaken;

  /// No description provided for @trashTitle.
  ///
  /// In pt, this message translates to:
  /// **'Lixeira'**
  String get trashTitle;

  /// No description provided for @trashEmptyTooltip.
  ///
  /// In pt, this message translates to:
  /// **'Esvaziar lixeira'**
  String get trashEmptyTooltip;

  /// No description provided for @trashLoadFailed.
  ///
  /// In pt, this message translates to:
  /// **'Não foi possível carregar a lixeira. {error}'**
  String trashLoadFailed(String error);

  /// No description provided for @trashNothingHere.
  ///
  /// In pt, this message translates to:
  /// **'A lixeira está vazia. Quando você apagar um arquivo — no celular, em outro aparelho ou na web —, ele aparece aqui e pode ser restaurado.'**
  String get trashNothingHere;

  /// No description provided for @trashRestore.
  ///
  /// In pt, this message translates to:
  /// **'Restaurar'**
  String get trashRestore;

  /// No description provided for @trashRestored.
  ///
  /// In pt, this message translates to:
  /// **'\"{name}\" restaurado.'**
  String trashRestored(String name);

  /// No description provided for @trashPurge.
  ///
  /// In pt, this message translates to:
  /// **'Excluir definitivamente'**
  String get trashPurge;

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
  /// **'{count, plural, =1{O arquivo da lixeira será excluído definitivamente. Isso não pode ser desfeito. Versões antigas de arquivos que ainda existem continuam guardadas.} other{Os {count} arquivos da lixeira serão excluídos definitivamente. Isso não pode ser desfeito. Versões antigas de arquivos que ainda existem continuam guardadas.}}'**
  String trashEmptyMessage(int count);

  /// No description provided for @trashEmptyConfirm.
  ///
  /// In pt, this message translates to:
  /// **'Esvaziar'**
  String get trashEmptyConfirm;

  /// No description provided for @trashEmptied.
  ///
  /// In pt, this message translates to:
  /// **'Lixeira esvaziada.'**
  String get trashEmptied;

  /// No description provided for @trashDeletedAt.
  ///
  /// In pt, this message translates to:
  /// **'apagado {when}'**
  String trashDeletedAt(String when);

  /// No description provided for @trashQuotaWarning.
  ///
  /// In pt, this message translates to:
  /// **'Sua cota está quase cheia (usa {used} de {total}). A Lixeira continua ocupando espaço: esvazie-a ou exclua definitivamente o que não precisa mais.'**
  String trashQuotaWarning(String used, String total);

  /// No description provided for @trashRuleByAdmin.
  ///
  /// In pt, this message translates to:
  /// **'{rule} Definido pelo administrador.'**
  String trashRuleByAdmin(String rule);

  /// No description provided for @trashEmptying.
  ///
  /// In pt, this message translates to:
  /// **'{count, plural, =1{Esvaziando a lixeira…} other{Esvaziando a lixeira ({count} arquivos)… Com muitos arquivos, pode levar alguns minutos.}}'**
  String trashEmptying(int count);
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
