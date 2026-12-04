/// Cheap change-detection fingerprint for one file: size + modification time.
/// Not a content hash — good enough to notice "this changed since last
/// pass" without reading every file's bytes on every poll, same tradeoff
/// most sync tools make for a fast scan.
class FileStat {
  const FileStat({required this.size, required this.modified});

  factory FileStat.fromJson(Map<String, dynamic> json) => FileStat(
    size: (json['size'] as num).toInt(),
    modified: DateTime.fromMillisecondsSinceEpoch(json['modified'] as int),
  );

  final int size;
  final DateTime modified;

  Map<String, dynamic> toJson() => {
    'size': size,
    'modified': modified.millisecondsSinceEpoch,
  };

  /// Compares at second resolution: local filesystems and the server's own
  /// timestamps don't reliably agree down to the millisecond, which would
  /// otherwise make every file look "changed" on every single pass.
  bool matches(FileStat other) =>
      size == other.size &&
      modified.millisecondsSinceEpoch ~/ 1000 ==
          other.modified.millisecondsSinceEpoch ~/ 1000;
}
