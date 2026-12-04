/// A file or directory, as returned by `GET /api/resources/<path>`. When
/// [isDir] is true, [items] holds the directory's children (the backend
/// flattens files.Listing into the same JSON object — see
/// server/files/file.go and files/listing.go).
class FileEntry {
  FileEntry({
    required this.path,
    required this.name,
    required this.size,
    required this.extension,
    required this.modified,
    required this.isDir,
    required this.isSymlink,
    required this.type,
    this.items = const [],
    this.numDirs = 0,
    this.numFiles = 0,
    this.sharedBy,
    this.sharedCanEdit = false,
    this.sharedGrantId,
  });

  factory FileEntry.fromJson(Map<String, dynamic> json) => FileEntry(
    path: json['path'] as String,
    name: json['name'] as String,
    size: (json['size'] as num).toInt(),
    extension: json['extension'] as String? ?? '',
    modified: DateTime.parse(json['modified'] as String),
    isDir: json['isDir'] as bool? ?? false,
    isSymlink: json['isSymlink'] as bool? ?? false,
    type: json['type'] as String? ?? '',
    items:
        (json['items'] as List<dynamic>?)
            ?.map((e) => FileEntry.fromJson(e as Map<String, dynamic>))
            .toList() ??
        const [],
    numDirs: (json['numDirs'] as num?)?.toInt() ?? 0,
    numFiles: (json['numFiles'] as num?)?.toInt() ?? 0,
    sharedBy: (json['shared'] as Map<String, dynamic>?)?['owner'] as String?,
    sharedCanEdit:
        (json['shared'] as Map<String, dynamic>?)?['mode'] == 'write',
    sharedGrantId:
        ((json['shared'] as Map<String, dynamic>?)?['grantId'] as num?)
            ?.toInt(),
  );

  final String path;
  final String name;
  final int size;
  final String extension;
  final DateTime modified;
  final bool isDir;
  final bool isSymlink;
  final String type;
  final List<FileEntry> items;
  final int numDirs;
  final int numFiles;

  /// Someone else's item shown in my files (shared with me): who shared
  /// it; null for my own.
  final String? sharedBy;

  /// Shared with "Pode editar" (otherwise "Pode ver").
  final bool sharedCanEdit;

  /// The share it came by — stable, so "already seen" can be remembered.
  final int? sharedGrantId;

  bool get isShared => sharedBy != null;
}
