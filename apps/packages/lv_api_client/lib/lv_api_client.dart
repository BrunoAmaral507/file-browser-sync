/// A typed HTTP client for the backend API — auth, files and the sync domain
/// (server/http/{auth,resource,sync_handlers}.go).
library;

export 'src/ignore_rules.dart';
export 'src/api_client.dart';
export 'src/apps_api.dart';
export 'src/copy_language.dart';
export 'src/auth_api.dart';
export 'src/exceptions.dart';
export 'src/files_api.dart';
export 'src/friendly_error.dart';
export 'src/models/file_entry.dart';
export 'src/models/sync_models.dart';
export 'src/server_address.dart';
export 'src/share_notice.dart';
export 'src/sharing_api.dart';
export 'src/sync_api.dart';
export 'src/sync_copy.dart';
export 'src/sync_events_client.dart';
