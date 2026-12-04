import 'package:flutter/services.dart';

/// The native window, through linux/runner/my_application.cc on Linux and
/// windows/runner/window_bridge.cpp on Windows. Both speak the same methods
/// and send the same events, so nothing above this class knows which system
/// it is running on.
class WindowChannel {
  WindowChannel._();

  static const _channel = MethodChannel('fbsync/window');

  static Future<void> show() async {
    try {
      await _channel.invokeMethod<void>('show');
    } on MissingPluginException {
      // Tests have no native side.
    }
  }

  static Future<void> setHideOnClose(bool value) async {
    try {
      await _channel.invokeMethod<void>('setHideOnClose', value);
    } on MissingPluginException {
      // Same as above.
    }
  }

  static Future<void> hide() async {
    try {
      await _channel.invokeMethod<void>('hide');
    } on MissingPluginException {
      // Same as above.
    }
  }

  /// Quitting has started: the window goes away now, and a launch from
  /// here on is kept for [releaseInstance] instead of activating this
  /// process.
  static Future<void> beginQuit() async {
    try {
      await _channel.invokeMethod<void>('beginQuit');
    } on MissingPluginException {
      // Same as above.
    }
  }

  /// Placeholders opened before Dart was listening (the double-click that
  /// started the app); from here on they arrive as "openFiles".
  static Future<List<String>> takePendingOpens() async {
    try {
      final list = await _channel.invokeMethod<List<dynamic>>(
        'takePendingOpens',
      );
      return list?.cast<String>() ?? const [];
    } on MissingPluginException {
      return const [];
    }
  }

  /// Start a fresh instance once this one has quit (after an update).
  static Future<void> requestReopen() async {
    try {
      await _channel.invokeMethod<void>('requestReopen');
    } on MissingPluginException {
      // Same as above.
    }
  }

  /// The local Syncthing is stopped: let the next launch start its own
  /// instance (and start it now if one came in while quitting).
  static Future<void> releaseInstance() async {
    try {
      await _channel.invokeMethod<void>('releaseInstance');
    } on MissingPluginException {
      // Same as above.
    }
  }

  /// Opens a file, folder or URL in whatever the system uses for it. Only
  /// the Windows runner answers this — see openPath() in open_path.dart,
  /// which is what the app actually calls.
  static Future<bool> openPath(String path) async {
    try {
      return await _channel.invokeMethod<bool>('openPath', path) ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Shows an item in the file manager, selected. Windows only, as above.
  static Future<bool> revealPath(String path) async {
    try {
      return await _channel.invokeMethod<bool>('revealPath', path) ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Tells the shell the file associations changed (after registering the
  /// placeholder type). Windows only, as above.
  static Future<void> refreshFileAssociations() async {
    try {
      await _channel.invokeMethod<void>('refreshFileAssociations');
    } on MissingPluginException {
      // Same as above.
    }
  }

  /// Events from the native window: the close button was pressed while a
  /// session is active (Dart decides what it does), and the window was
  /// hidden / shown again.
  static void listen({
    required VoidCallback onCloseRequested,
    required VoidCallback onHidden,
    required VoidCallback onShown,
    void Function(List<String> paths)? onOpenFiles,
    VoidCallback? onQuitRequested,
  }) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'openFiles':
          onOpenFiles?.call((call.arguments as List).cast<String>());
        case 'closeRequested':
          onCloseRequested();
        case 'windowHidden':
          onHidden();
        case 'windowShown':
          onShown();
        // "Sair" from the app's icon (fbsync_desktop --quit), from the tray,
        // or Windows ending the session.
        case 'quitRequested':
          onQuitRequested?.call();
      }
    });
  }
}
