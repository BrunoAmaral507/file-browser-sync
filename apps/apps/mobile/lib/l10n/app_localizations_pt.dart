// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Portuguese (`pt`).
class AppLocalizationsPt extends AppLocalizations {
  AppLocalizationsPt([String locale = 'pt']) : super(locale);

  @override
  String get bgFailureTitle => 'A sincronização não está acontecendo';

  @override
  String bgFailureBody(int count) {
    return 'As últimas $count tentativas falharam. Abra o app para entrar de novo ou conferir o servidor.';
  }

  @override
  String bgFailureBodyWithReason(int count, String reason) {
    return 'As últimas $count tentativas falharam. Último erro: $reason';
  }

  @override
  String get bgChannelName => 'Problemas na sincronização';

  @override
  String get bgChannelDescription =>
      'Avisa quando a sincronização em segundo plano falha seguidamente.';

  @override
  String get engineFolderMissing => 'Pasta local não encontrada.';

  @override
  String engineServerReadFailed(String error) {
    return 'Não foi possível ler a pasta no servidor: $error';
  }

  @override
  String engineCaseClash(String names) {
    return 'Nomes que só mudam em maiúsculas e minúsculas não cabem juntos no celular: $names. Renomeie um deles.';
  }

  @override
  String get engineStorageChanged =>
      'A pasta do celular não é a mesma que sincronizava aqui: pode ser outro cartão SD, ou ela foi apagada e criada de novo. Nada foi alterado. Se é a pasta certa, toque em ⋮, Parar de sincronizar neste celular, e escolha a pasta outra vez em Outros aparelhos.';

  @override
  String get commonCancel => 'Cancelar';

  @override
  String get commonRetry => 'Tentar de novo';

  @override
  String get commonBack => 'Voltar';

  @override
  String get commonOptions => 'Opções';

  @override
  String get commonNotNow => 'Agora não';

  @override
  String get commonContinue => 'Continuar';

  @override
  String get commonOpen => 'Abrir';

  @override
  String get commonRefresh => 'Atualizar';

  @override
  String get commonAllow => 'Permitir';

  @override
  String get drawerOpen => 'Abrir menu';

  @override
  String get navFiles => 'Arquivos';

  @override
  String get navServerFiles => 'Arquivos do servidor';

  @override
  String get navTrash => 'Lixeira';

  @override
  String get navSync => 'Outros aparelhos';

  @override
  String get navAccount => 'Minha conta';

  @override
  String get accountTitle => 'Minha conta';

  @override
  String get accountLogout => 'Sair da conta';

  @override
  String get accountLogoutTitle => 'Sair da conta?';

  @override
  String accountLogoutMessage(String username) {
    return 'Você sai da conta \"$username\" neste celular. O backup de fotos e as pastas sincronizadas param até você entrar de novo.';
  }

  @override
  String get accountLogoutConfirm => 'Sair';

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
  String get filesRoot => 'Arquivos do servidor';

  @override
  String filesOpening(String name) {
    return 'Abrindo $name';
  }

  @override
  String filesNoAppToOpen(String name) {
    return 'Nenhum app deste celular abre \"$name\".';
  }

  @override
  String filesCannotOpen(String name) {
    return 'Não foi possível abrir \"$name\".';
  }

  @override
  String filesCannotDownload(String name, String error) {
    return 'Não foi possível baixar \"$name\". $error';
  }

  @override
  String filesLoadFailed(String error) {
    return 'Não foi possível abrir esta pasta. $error';
  }

  @override
  String get filesEmpty => 'Esta pasta está vazia.';

  @override
  String filesSharedBy(String owner) {
    return 'Compartilhada por $owner';
  }

  @override
  String filesChangedHere(String name) {
    return 'Você alterou \"$name\" neste celular.';
  }

  @override
  String get filesChangedHereHint =>
      'A cópia aberta aqui é temporária. Sem enviar, a alteração não chega ao servidor nem aos seus outros aparelhos.';

  @override
  String get filesSendBack => 'Enviar ao servidor';

  @override
  String filesSendBackDone(String name) {
    return '\"$name\" foi atualizado no servidor.';
  }

  @override
  String filesSendBackFailed(String name, String error) {
    return 'Não foi possível enviar \"$name\". $error';
  }

  @override
  String shareOneBody(String owner, String name) {
    return '$owner compartilhou “$name” com você.';
  }

  @override
  String shareManyBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count itens novos foram compartilhados com você.',
      one: '1 item novo foi compartilhado com você.',
      zero: '$count itens novos foram compartilhados com você.',
    );
    return '$_temp0';
  }

  @override
  String get shareOpen => 'Ver';

  @override
  String get ignoredTitle => 'Itens ignorados';

  @override
  String get ignoredAdvanced => 'Opções avançadas';

  @override
  String get ignoredHelp =>
      'Um item por linha. Exemplos: *.tmp ignora todo arquivo .tmp; node_modules deixa de fora essa pasta onde ela estiver. Vale para a pasta em todos os aparelhos. Nada é apagado: o que for ignorado só para de sincronizar.';

  @override
  String get ignoredLabel => 'Itens ignorados';

  @override
  String ignoredBadLine(String line) {
    return 'O celular não entende esta linha: $line';
  }

  @override
  String get ignoredSave => 'Salvar';

  @override
  String ignoreUnsupported(String line) {
    return 'A linha \"$line\" de Itens ignorados não funciona no celular, então esta pasta não sincroniza aqui até ela ser mudada. Nada foi enviado nem apagado.';
  }

  @override
  String get conflictsTitle => 'Conflitos';

  @override
  String get conflictsIntro =>
      'O mesmo arquivo foi alterado em dois lugares antes de sincronizar, então as duas versões foram guardadas. Escolha com qual ficar.';

  @override
  String get conflictsEmpty => 'Nenhum conflito nesta pasta.';

  @override
  String get conflictsCurrent => 'Versão atual';

  @override
  String get conflictsCopy => 'Cópia em conflito';

  @override
  String get conflictsMissing => 'O arquivo original não existe mais.';

  @override
  String get conflictsUnreadable => 'Não foi possível ler a cópia.';

  @override
  String conflictsSide(String date, String size) {
    return 'Alterado em $date · $size';
  }

  @override
  String get conflictsKeepCurrent => 'Ficar com a atual';

  @override
  String get conflictsKeepCopy => 'Ficar com a cópia';

  @override
  String get conflictsKeepCurrentTitle => 'Ficar com a versão atual?';

  @override
  String get conflictsKeepCopyTitle => 'Ficar com a cópia em conflito?';

  @override
  String conflictsKeepCurrentMessage(String name) {
    return 'A cópia em conflito de \"$name\" sai da pasta e fica guardada em Versões antigas. A versão atual continua como está.';
  }

  @override
  String conflictsKeepCopyMessage(String name) {
    return 'A cópia em conflito passa a ser a versão atual de \"$name\". A versão atual de agora fica guardada em Versões antigas.';
  }

  @override
  String conflictsResolved(String name) {
    return 'Conflito de \"$name\" resolvido.';
  }

  @override
  String get versionsTitle => 'Versões antigas';

  @override
  String get versionsEmpty =>
      'Nenhuma versão antiga nesta pasta. Elas aparecem quando um arquivo é alterado ou apagado.';

  @override
  String get versionsSearch => 'Procurar por nome';

  @override
  String get versionsNoMatch => 'Nenhum arquivo com esse nome.';

  @override
  String versionsCount(int count) {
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
  String get versionsDeleted => 'apagado da pasta';

  @override
  String get versionsRestoreTitle => 'Restaurar esta versão?';

  @override
  String versionsRestoreMessage(String name, String date) {
    return '\"$name\" volta a ser como era em $date. O conteúdo de agora fica guardado como versão antiga.';
  }

  @override
  String versionsRestored(String name) {
    return '\"$name\" restaurado.';
  }

  @override
  String get loginSubtitle => 'Entre com a conta do seu servidor.';

  @override
  String get loginServerLabel => 'Endereço do servidor';

  @override
  String get loginServerRequired => 'Informe o endereço do servidor.';

  @override
  String get loginUserLabel => 'Usuário';

  @override
  String get loginUserRequired => 'Informe o usuário.';

  @override
  String get loginPasswordLabel => 'Senha';

  @override
  String get loginShowPassword => 'Mostrar senha';

  @override
  String get loginHidePassword => 'Esconder senha';

  @override
  String get loginPasswordRequired => 'Informe a senha.';

  @override
  String get loginSubmit => 'Entrar';

  @override
  String get loginBadCredentials => 'Usuário ou senha incorretos.';

  @override
  String get loginCannotConnect =>
      'Não foi possível conectar. Confira o endereço digitado e a sua conexão.';

  @override
  String get loginNotThisServer =>
      'Não há um File Browser Sync nesse endereço. Confira se ele está certo.';

  @override
  String get loginOpening => 'Abrindo sua sessão…';

  @override
  String loginOpeningAt(String server) {
    return 'em $server';
  }

  @override
  String get loginSlowServer => 'O servidor está demorando para responder.';

  @override
  String get loginReopenHint =>
      'Confira a rede. Enquanto isso, o backup em segundo plano continua tentando sozinho.';

  @override
  String get loginOtherAccount => 'Entrar com outra conta';

  @override
  String sessionReopenFailed(String server) {
    return 'Não foi possível conectar a $server. Sua sessão continua salva.';
  }

  @override
  String get loginPlainHttpWarning =>
      'Sem criptografia: a senha atravessaria a internet aberta. Use https://.';

  @override
  String get phoneTitle => 'Arquivos';

  @override
  String get phoneEmpty =>
      'Nenhuma pasta sincronizada neste celular ainda.\n\nO que você sincronizar aqui fica disponível mesmo sem internet. As pastas da sua conta que não estão aqui ficam em Outros aparelhos.';

  @override
  String get phoneFolderEmpty => 'Nenhum arquivo nesta pasta, neste celular.';

  @override
  String phoneFolderLoadFailed(String error) {
    return 'Não foi possível ler esta pasta do celular. $error';
  }

  @override
  String get phoneNeedsAccess =>
      'Para mostrar os arquivos desta pasta, o app precisa do acesso a todos os arquivos do celular.';

  @override
  String phoneOpenFolder(String name) {
    return 'Abrir \"$name\" neste celular';
  }

  @override
  String get phoneStopHere => 'Parar de sincronizar neste celular';

  @override
  String get phoneStopHereTitle => 'Parar de sincronizar neste celular?';

  @override
  String phoneStopHereMessage(String name) {
    return '\"$name\" deixa de sincronizar neste celular e volta para Outros aparelhos. Nenhum arquivo é apagado — nem os que já estão aqui, nem os do servidor, nem nos seus outros aparelhos.';
  }

  @override
  String get phoneStopHereConfirm => 'Parar aqui';

  @override
  String phoneStopHereDone(String name) {
    return '\"$name\" não sincroniza mais neste celular.';
  }

  @override
  String get phoneRemoveFromServer => 'Remover a pasta da sincronização';

  @override
  String phoneItemOptions(String name) {
    return 'Opções de \"$name\"';
  }

  @override
  String get phoneRename => 'Renomear';

  @override
  String get phoneNewName => 'Novo nome';

  @override
  String get phoneRenameInvalid =>
      'Use um nome sem \"/\" e que não comece com ponto.';

  @override
  String phoneRenameExists(String name) {
    return 'Já existe \"$name\" aqui.';
  }

  @override
  String get phoneDelete => 'Excluir';

  @override
  String phoneDeleteTitle(String name) {
    return 'Excluir \"$name\"?';
  }

  @override
  String get phoneDeleteFileMessage =>
      'Sai deste celular e do servidor, onde fica na Lixeira.';

  @override
  String get phoneDeleteFolderMessage =>
      'A pasta sai deste celular com tudo o que tem dentro, e do servidor também, onde os arquivos ficam na Lixeira.';

  @override
  String phoneActionFailed(String name) {
    return 'Não foi possível: $name';
  }

  @override
  String get phoneNestedTitle => 'Esta pasta já sincroniza';

  @override
  String phoneNestedMessage(String name) {
    return 'Ela fica dentro de \"$name\" (ou contém essa pasta), que já sincroniza neste celular. Tudo o que está nela já vai para o servidor por \"$name\". Duas sincronizações na mesma pasta mandariam cada arquivo para dois lugares, e uma exclusão voltaria pela outra.';
  }

  @override
  String get phoneNestedOk => 'Entendi';

  @override
  String get phoneAdd => 'Adicionar';

  @override
  String get phoneNewFolder => 'Nova pasta';

  @override
  String get phoneNewFile => 'Novo arquivo';

  @override
  String get phoneNewFileDefault => 'Novo arquivo.txt';

  @override
  String get phoneCreate => 'Criar';

  @override
  String get phoneCopying => 'Copiando para a pasta…';

  @override
  String get phoneCopyFiles => 'Copiar arquivos para cá';

  @override
  String get phoneCopyFolder => 'Copiar uma pasta para cá';

  @override
  String get phoneCopyHint =>
      'Uma cópia — o original fica onde está. Vai para o servidor na sincronização.';

  @override
  String phoneCopied(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count itens copiados',
      one: '1 item copiado',
      zero: '$count itens copiados',
    );
    return '$_temp0. Sincronizando…';
  }

  @override
  String get phoneCopyIntoItself =>
      'Não dá para copiar uma pasta para dentro dela mesma.';

  @override
  String get phoneName => 'Nome';

  @override
  String get syncTitle => 'Outros aparelhos';

  @override
  String get syncAllNow => 'Sincronizar tudo agora';

  @override
  String get syncNewFolder => 'Nova pasta';

  @override
  String get syncNewFolderTooltip => 'Sincronizar uma pasta deste celular';

  @override
  String syncLoadFailed(String error) {
    return 'Não foi possível carregar as pastas. $error';
  }

  @override
  String syncFolderResult(String name, String result) {
    return '$name: $result';
  }

  @override
  String syncFolderDenied(String name, String reason) {
    return '\"$name\": $reason';
  }

  @override
  String syncFolderFailed(String name, String error) {
    return 'Não foi possível sincronizar \"$name\". $error';
  }

  @override
  String syncAllFailed(String error) {
    return 'Não foi possível sincronizar. $error';
  }

  @override
  String get syncAllDoneNothing =>
      'Sincronização concluída. Já estava tudo em dia.';

  @override
  String syncAllDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Sincronização concluída: $count arquivos.',
      one: 'Sincronização concluída: 1 arquivo.',
      zero: 'Sincronização concluída: $count arquivos.',
    );
    return '$_temp0';
  }

  @override
  String get syncSummaryNothing => 'já estava tudo em dia.';

  @override
  String syncSummaryUploaded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count enviados',
      one: '1 enviado',
      zero: '$count enviados',
    );
    return '$_temp0';
  }

  @override
  String syncSummaryDownloaded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recebidos',
      one: '1 recebido',
      zero: '$count recebidos',
    );
    return '$_temp0';
  }

  @override
  String syncSummaryDeletedLocally(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count removidos no celular',
      one: '1 removido no celular',
      zero: '$count removidos no celular',
    );
    return '$_temp0';
  }

  @override
  String syncSummaryDeletedRemotely(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count removidos no servidor',
      one: '1 removido no servidor',
      zero: '$count removidos no servidor',
    );
    return '$_temp0';
  }

  @override
  String syncSummaryConflicts(int count) {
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
  String syncSummaryFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count falhas',
      one: '1 falha',
      zero: '$count falhas',
    );
    return '$_temp0';
  }

  @override
  String syncPauseFailed(String name, String error) {
    return 'Não foi possível pausar \"$name\". $error';
  }

  @override
  String syncResumeFailed(String name, String error) {
    return 'Não foi possível retomar \"$name\". $error';
  }

  @override
  String get syncStopTitle => 'Parar de sincronizar?';

  @override
  String syncStopMessage(String name) {
    return '\"$name\" deixa de ser sincronizada. Nenhum arquivo é apagado, nem neste celular nem no servidor.';
  }

  @override
  String get syncStop => 'Parar de sincronizar';

  @override
  String syncStopFailed(String name, String error) {
    return 'Não foi possível parar de sincronizar \"$name\". $error';
  }

  @override
  String get syncPickFolderTitle =>
      'Escolha a pasta do celular para sincronizar';

  @override
  String syncCreateFailed(String error) {
    return 'Não foi possível criar a pasta. $error';
  }

  @override
  String get syncInternalStorage => 'Armazenamento interno';

  @override
  String get syncInProgress => 'Sincronizando…';

  @override
  String syncSharedBy(String owner) {
    return 'Compartilhada por $owner';
  }

  @override
  String syncNowTooltip(String name) {
    return 'Sincronizar \"$name\" agora';
  }

  @override
  String syncMoreOptionsFor(String name) {
    return 'Mais opções de \"$name\"';
  }

  @override
  String get syncResume => 'Retomar';

  @override
  String get syncPause => 'Pausar';

  @override
  String get syncOpenTrash => 'Abrir Lixeira';

  @override
  String get syncNewFolderTitle => 'Nova pasta sincronizada';

  @override
  String get syncOnPhone => 'No celular';

  @override
  String get syncNameLabel => 'Nome';

  @override
  String get syncServerFolderLabel => 'Pasta no servidor';

  @override
  String get syncServerFolderHint => 'Escolher…';

  @override
  String get syncModeLabel => 'Modo';

  @override
  String get syncCreate => 'Criar';

  @override
  String get syncDeviceWord => 'celular';

  @override
  String get statusDiskMissing => 'Disco ausente';

  @override
  String get statusPaused => 'Pausada';

  @override
  String get statusWaitingFirst => 'Aguardando a primeira sincronização';

  @override
  String get statusLastFailed => 'Erro na última sincronização';

  @override
  String get statusUpToDate => 'Em dia';

  @override
  String updateAvailable(String version) {
    return 'Nova versão $version disponível.';
  }

  @override
  String updateInstallerFailed(String message) {
    return 'O instalador não abriu: $message';
  }

  @override
  String updateDownloadFailed(String error) {
    return 'Não foi possível baixar. $error';
  }

  @override
  String get updateAction => 'Atualizar';

  @override
  String get storageAccessTitle => 'Permitir acesso às pastas';

  @override
  String get storageAccessMessage =>
      'Para sincronizar uma pasta do celular — inclusive a da câmera — o Android pede a permissão \"Acesso a todos os arquivos\".\n\nNa tela que vai abrir, ligue a opção para o File Browser Sync e volte para o app.';

  @override
  String get storageAccessOpenSettings => 'Abrir ajustes';

  @override
  String get storageAccessDenied =>
      'Sem permissão para ler a pasta do celular. Permita \"Acesso a todos os arquivos\" para o File Browser Sync nos ajustes do Android.';

  @override
  String syncHereDone(String name) {
    return '\"$name\" agora sincroniza neste celular.';
  }

  @override
  String syncHereFailed(String name, String error) {
    return 'Não foi possível sincronizar \"$name\" neste celular. $error';
  }

  @override
  String syncHerePickFolder(String name) {
    return 'Escolha onde guardar \"$name\" neste celular.';
  }

  @override
  String get syncHereMeasuring => 'Vendo o tamanho no servidor…';

  @override
  String syncHereServerSize(String size, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count arquivos',
      one: '1 arquivo',
      zero: '$count arquivos',
    );
    return 'São $size em $_temp0, e tudo isso vai ser baixado para este celular.';
  }

  @override
  String syncHereServerSizePartial(String size, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count arquivos',
      one: '1 arquivo',
      zero: '$count arquivos',
    );
    return 'São mais de $size (mais de $_temp0), e tudo isso vai ser baixado para este celular.';
  }

  @override
  String syncResumeDone(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count arquivos já estavam',
      one: '1 arquivo já estava',
      zero: '$count arquivos já estavam',
    );
    return 'Sincronização de \"$name\" retomada: $_temp0 em dia. Nada foi apagado.';
  }

  @override
  String syncResumeChecked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count arquivos serão conferidos',
      one: '1 arquivo será conferido',
      zero: '$count arquivos serão conferidos',
    );
    return '$_temp0.';
  }

  @override
  String get syncScanning =>
      'Procurando pastas que já sincronizavam neste celular…';

  @override
  String get syncResumeHere => 'Retomar aqui';

  @override
  String syncFoundHere(String path) {
    return 'Já sincronizava aqui: $path';
  }

  @override
  String get syncFolderInUseTitle => 'Esta pasta do celular já está em uso';

  @override
  String syncFolderInUseMessage(String other) {
    return 'Ela já sincroniza com \"$other\". Duas sincronizações na mesma pasta podem misturar e duplicar arquivos.';
  }

  @override
  String get syncFolderOtherName => 'outra pasta da sua conta';

  @override
  String get syncMarkedForOtherTitle => 'Esta pasta é de outra sincronização';

  @override
  String syncMarkedForOtherMessage(String other) {
    return 'Ela já foi sincronizada com \"$other\". Continuar vai misturar as duas.';
  }

  @override
  String get syncOtherServerTitle => 'Esta pasta veio de outro servidor';

  @override
  String syncOtherServerMessage(String server) {
    return 'Ela foi sincronizada com $server. Continuar começa do zero, sem aproveitar o que já está aqui.';
  }

  @override
  String get syncLinkAnyway => 'Usar mesmo assim';

  @override
  String get statusWaitingConnection => 'Aguardando conexão';

  @override
  String get syncOffline =>
      'Sem conexão com o servidor. A sincronização continua quando ela voltar.';

  @override
  String syncAllProblem(String folders, String reason) {
    return 'Não sincronizou tudo em: $folders. $reason';
  }

  @override
  String get activityQueued => 'Na fila';

  @override
  String activityUploading(String file) {
    return 'Enviando $file';
  }

  @override
  String activityDownloading(String file) {
    return 'Recebendo $file';
  }

  @override
  String activityAmount(String done, String total) {
    return '$done de $total';
  }

  @override
  String get transferChannel => 'Sincronização em andamento';

  @override
  String updateDownloading(String version) {
    return 'Baixando a versão $version…';
  }

  @override
  String updateDownloadingPct(String version, int percent) {
    return 'Baixando a versão $version… $percent%';
  }

  @override
  String get transferDoneTitle => 'Sincronização concluída';

  @override
  String transferDoneSent(String name) {
    return 'Enviado: $name';
  }

  @override
  String transferDoneReceived(String name) {
    return 'Recebido: $name';
  }

  @override
  String transferDoneMany(int count) {
    return '$count arquivos sincronizados';
  }

  @override
  String get syncServerFolderNew => 'Será criada no servidor.';

  @override
  String get syncServerFolderExists =>
      'Já existe no servidor: o conteúdo dos dois lados será juntado.';

  @override
  String phoneOnServer(String path) {
    return 'No servidor: $path';
  }

  @override
  String get pickTitle => 'Escolha a pasta no servidor';

  @override
  String get pickEmpty => 'Nenhuma pasta aqui dentro.';

  @override
  String get pickAlreadySynced => 'Já sincronizada';

  @override
  String get pickNewFolder => 'Nova pasta aqui';

  @override
  String pickUse(String name) {
    return 'Usar \"$name\"';
  }

  @override
  String get pickUseName => 'Usar este nome';

  @override
  String get pickInsideSynced => 'Esta pasta já é sincronizada. Escolha outra.';

  @override
  String get pickHoldsSynced =>
      'Já há uma pasta sincronizada aqui dentro. Dá para criar uma nova ao lado dela.';

  @override
  String get pickNameInvalid =>
      'O nome não pode ter \"/\" nem começar com ponto.';

  @override
  String get pickNameTaken =>
      'Já existe algo com esse nome aqui. Para usar uma pasta que já existe, volte e abra ela.';

  @override
  String get trashTitle => 'Lixeira';

  @override
  String get trashEmptyTooltip => 'Esvaziar lixeira';

  @override
  String trashLoadFailed(String error) {
    return 'Não foi possível carregar a lixeira. $error';
  }

  @override
  String get trashNothingHere =>
      'A lixeira está vazia. Quando você apagar um arquivo — no celular, em outro aparelho ou na web —, ele aparece aqui e pode ser restaurado.';

  @override
  String get trashRestore => 'Restaurar';

  @override
  String trashRestored(String name) {
    return '\"$name\" restaurado.';
  }

  @override
  String get trashPurge => 'Excluir definitivamente';

  @override
  String get trashPurgeTitle => 'Excluir definitivamente?';

  @override
  String trashPurgeMessage(String name) {
    return '\"$name\" e todas as versões guardadas dele serão excluídos definitivamente. Isso não pode ser desfeito.';
  }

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
      other:
          'Os $count arquivos da lixeira serão excluídos definitivamente. Isso não pode ser desfeito. Versões antigas de arquivos que ainda existem continuam guardadas.',
      one: 'O arquivo da lixeira será excluído definitivamente. Isso não pode ser desfeito. Versões antigas de arquivos que ainda existem continuam guardadas.',
    );
    return '$_temp0';
  }

  @override
  String get trashEmptyConfirm => 'Esvaziar';

  @override
  String get trashEmptied => 'Lixeira esvaziada.';

  @override
  String trashDeletedAt(String when) {
    return 'apagado $when';
  }

  @override
  String trashQuotaWarning(String used, String total) {
    return 'Sua cota está quase cheia (usa $used de $total). A Lixeira continua ocupando espaço: esvazie-a ou exclua definitivamente o que não precisa mais.';
  }

  @override
  String trashRuleByAdmin(String rule) {
    return '$rule Definido pelo administrador.';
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
}
