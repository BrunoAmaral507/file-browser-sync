#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  // The one window (the app is single-instance: a second launch activates
  // this process again, which re-shows the window instead of opening a
  // second copy with a second local sync engine).
  GtkWindow* window;
  // "fbsync/window": lets Dart show the window again (tray "Abrir") and
  // decide whether the close button hides or quits.
  FlMethodChannel* window_channel;
  // Set by Dart while a session is syncing: the close button then hides the
  // window and syncing carries on in the background.
  gboolean hide_on_close;
  // Started with --background (login autostart): no window until asked.
  gboolean start_hidden;
  // Set by Dart when it starts quitting (stopping the local Syncthing takes
  // a moment). A launch in that window still reaches this process, which is
  // going away: it is remembered in reopen_requested and a fresh instance is
  // started once this one has let go — see release_instance().
  gboolean quitting;
  gboolean reopen_requested;
  // Placeholders (.fbsync) opened from the file manager before Dart asked
  // for them ("takePendingOpens"); after that they go straight to Dart.
  GPtrArray* pending_opens;
  gboolean dart_takes_opens;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  if (self->start_hidden) return;
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

static void notify_dart(MyApplication* self, const gchar* method) {
  if (self->window_channel == nullptr) return;
  fl_method_channel_invoke_method(self->window_channel, method, nullptr,
                                  nullptr, nullptr, nullptr);
}

static void show_window(MyApplication* self) {
  self->start_hidden = FALSE;
  gtk_widget_show(GTK_WIDGET(self->window));
  gtk_window_present(self->window);
  notify_dart(self, "windowShown");
}

static void hide_window(MyApplication* self) {
  gtk_widget_hide(GTK_WIDGET(self->window));
  notify_dart(self, "windowHidden");
}

// Last step before the process exits, after Dart stopped the local
// Syncthing: give up the single-instance name so the next launch starts its
// own instance instead of activating this dying one, and start that launch
// now if one already came in while quitting. Never earlier — two instances
// would mean two Syncthings on the same folders.
static void release_instance(MyApplication* self) {
  GDBusConnection* bus =
      g_application_get_dbus_connection(G_APPLICATION(self));
  if (bus != nullptr) {
    g_autoptr(GError) error = nullptr;
    GVariant* reply = g_dbus_connection_call_sync(
        bus, "org.freedesktop.DBus", "/org/freedesktop/DBus",
        "org.freedesktop.DBus", "ReleaseName",
        g_variant_new("(s)", APPLICATION_ID), G_VARIANT_TYPE("(u)"),
        G_DBUS_CALL_FLAGS_NONE, 2000, nullptr, &error);
    // Only the call matters; newer clang rejects an unused g_autoptr (-Werror).
    if (reply != nullptr) g_variant_unref(reply);
    if (error != nullptr) {
      g_warning("Releasing %s: %s", APPLICATION_ID, error->message);
    }
  }
  if (!self->reopen_requested) return;
  // From an AppImage, /proc/self/exe is inside a mount that goes away with
  // this process: relaunch the AppImage itself.
  const gchar* appimage = g_getenv("APPIMAGE");
  g_autofree gchar* exe =
      appimage != nullptr ? g_strdup(appimage)
                          : g_file_read_link("/proc/self/exe", nullptr);
  if (exe == nullptr) return;
  // Replaced by an update (.deb): the link reads "<path> (deleted)", and
  // the new binary is at <path>.
  if (g_str_has_suffix(exe, " (deleted)")) {
    exe[strlen(exe) - strlen(" (deleted)")] = '\0';
  }
  gchar* argv[] = {exe, nullptr};
  g_autoptr(GError) error = nullptr;
  if (!g_spawn_async(nullptr, argv, nullptr, G_SPAWN_DEFAULT, nullptr,
                     nullptr, nullptr, &error)) {
    g_warning("Reopening after quit: %s", error->message);
  }
}

// The close button while a session is active: Dart decides — hide and keep
// syncing, ask first (no tray to bring it back from), or quit for real.
// Without a session it simply closes.
static gboolean window_delete_cb(GtkWidget* widget, GdkEvent* event,
                                 MyApplication* self) {
  if (!self->hide_on_close) return FALSE;
  notify_dart(self, "closeRequested");
  return TRUE;
}

static void window_method_cb(FlMethodChannel* channel,
                             FlMethodCall* method_call, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(method_call);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (g_strcmp0(method, "show") == 0) {
    show_window(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "hide") == 0) {
    hide_window(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "setHideOnClose") == 0) {
    FlValue* args = fl_method_call_get_args(method_call);
    self->hide_on_close = args != nullptr &&
                          fl_value_get_type(args) == FL_VALUE_TYPE_BOOL &&
                          fl_value_get_bool(args);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "beginQuit") == 0) {
    self->quitting = TRUE;
    gtk_widget_hide(GTK_WIDGET(self->window));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "releaseInstance") == 0) {
    release_instance(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "requestReopen") == 0) {
    self->reopen_requested = TRUE;
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "takePendingOpens") == 0) {
    g_autoptr(FlValue) list = fl_value_new_list();
    for (guint i = 0; i < self->pending_opens->len; i++) {
      fl_value_append_take(
          list, fl_value_new_string(static_cast<const gchar*>(
                    g_ptr_array_index(self->pending_opens, i))));
    }
    g_ptr_array_set_size(self->pending_opens, 0);
    self->dart_takes_opens = TRUE;
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(list));
  } else if (g_strcmp0(method, "startedHidden") == 0) {
    response = FL_METHOD_RESPONSE(
        fl_method_success_response_new(fl_value_new_bool(self->start_hidden)));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(method_call, response, nullptr);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  // Activated again (the app was launched while already running, possibly
  // hidden in the background): bring the existing window back.
  if (self->window != nullptr) {
    // Unless it is quitting: then the window is reopened by a fresh
    // instance once this one is gone.
    if (self->quitting) {
      self->reopen_requested = TRUE;
      return;
    }
    show_window(self);
    return;
  }
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  g_signal_connect(window, "delete-event", G_CALLBACK(window_delete_cb), self);

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "File Browser Sync");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "File Browser Sync");
  }

  gtk_window_set_default_size(window, 1280, 770);
  // Dialogs do not shrink: squeezed vertically, the folder dialog's
  // "Opções avançadas" fell below the fold with no scrollbar in sight.
  // Same floor as kMinimumWindowSize in windows/runner/win32_window.cpp.
  // GTK counts the content only; 770 + title bar ≈ the 800 of Windows.
  gtk_widget_set_size_request(GTK_WIDGET(window), 1000, 770);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->window_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)), "fbsync/window",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->window_channel,
                                            window_method_cb, self, nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::open: placeholders double-clicked in the file
// manager ("Abrir com File Browser Sync"). Never shows the window — the
// file opens in its own app once downloaded. A first launch this way starts
// hidden, like the login autostart.
static void my_application_open(GApplication* application, GFile** files,
                                gint n_files, const gchar* hint) {
  MyApplication* self = MY_APPLICATION(application);
  if (self->quitting) return;
  if (self->window == nullptr) {
    self->start_hidden = TRUE;
    my_application_activate(application);
  }
  g_autoptr(FlValue) list = fl_value_new_list();
  for (gint i = 0; i < n_files; i++) {
    g_autofree gchar* path = g_file_get_path(files[i]);
    if (path == nullptr) continue;
    if (self->dart_takes_opens && self->window_channel != nullptr) {
      fl_value_append_take(list, fl_value_new_string(path));
    } else {
      g_ptr_array_add(self->pending_opens, g_strdup(path));
    }
  }
  if (fl_value_get_length(list) > 0) {
    fl_method_channel_invoke_method(self->window_channel, "openFiles", list,
                                    nullptr, nullptr, nullptr);
  }
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);
  // Anything not a flag is a file to open (a placeholder, from the file
  // manager's .desktop entry: Exec=... %F).
  g_autoptr(GPtrArray) files = g_ptr_array_new_with_free_func(g_object_unref);
  gboolean quit = FALSE;
  for (gchar** arg = *arguments + 1; *arg != nullptr; arg++) {
    if (g_strcmp0(*arg, "--quit") == 0) {
      quit = TRUE;
    } else if (g_strcmp0(*arg, "--background") == 0) {
      self->start_hidden = TRUE;
    } else if (!g_str_has_prefix(*arg, "--")) {
      g_ptr_array_add(files, g_file_new_for_commandline_arg(*arg));
    }
  }

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  // --quit: tell the running instance to quit; with none running there is
  // nothing to do (never start one just to stop it).
  if (quit) {
    if (g_application_get_is_remote(application)) {
      g_action_group_activate_action(G_ACTION_GROUP(application), "quit",
                                     nullptr);
    }
    *exit_status = 0;
    return TRUE;
  }

  // Registered as primary or remote alike: a running instance (maybe
  // hidden) receives these through DBus.
  if (files->len > 0) {
    g_application_open(application,
                       reinterpret_cast<GFile**>(files->pdata), files->len,
                       "");
  } else {
    g_application_activate(application);
  }
  *exit_status = 0;

  return TRUE;
}

// "Sair" from the app's icon (the .desktop action runs `--quit`): the
// running instance gets it over DBus and quits the same way the tray's
// "Sair" does — Dart stops the local Syncthing first (endProcess).
static void quit_action_cb(GSimpleAction* action, GVariant* parameter,
                           gpointer user_data) {
  notify_dart(MY_APPLICATION(user_data), "quitRequested");
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);

  g_autoptr(GSimpleAction) quit = g_simple_action_new("quit", nullptr);
  g_signal_connect(quit, "activate", G_CALLBACK(quit_action_cb), application);
  g_action_map_add_action(G_ACTION_MAP(application), G_ACTION(quit));
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->window_channel);
  g_clear_pointer(&self->pending_opens, g_ptr_array_unref);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->open = my_application_open;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {
  self->pending_opens = g_ptr_array_new_with_free_func(g_free);
}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_HANDLES_OPEN, nullptr));
}
