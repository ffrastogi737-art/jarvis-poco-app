import 'dart:io';
import 'package:path/path.dart' as p;

/// Clothing photos on this phone: `root/userId/itemId.jpg`. The same relative path is used in cloud Storage.
class ImageStore {
  final String root;
  const ImageStore(this.root);

  File fileFor(String rel) => File(p.join(root, rel));

  /// Absolute path if the photo exists on this phone, else ''.
  String resolve(String rel) {
    if (rel.isEmpty) return '';
    final f = fileFor(rel);
    return f.existsSync() ? f.path : '';
  }

  Future<void> write(String rel, List<int> bytes) async {
    final f = fileFor(rel);
    await f.parent.create(recursive: true);
    await f.writeAsBytes(bytes, flush: true);
  }

  void delete(String rel) {
    if (rel.isEmpty) return;
    try {
      final f = fileFor(rel);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {/* best effort */}
  }

  /// Deletes photos in this user's folder that no item points to any more (orphans). Returns how many were removed.
  /// Files younger than [grace] are kept: a photo that was JUST taken is not saved as an item yet (the camera sends the
  /// app to the background, and coming back starts a full sync — it used to delete the new photo).
  int sweep(String uid, Set<String> keep, {Duration grace = const Duration(hours: 24)}) {
    final cutoff = DateTime.now().subtract(grace);
    final dir = Directory(p.join(root, uid));
    if (!dir.existsSync()) return 0;
    var n = 0;
    for (final e in dir.listSync().whereType<File>()) {
      if (!keep.contains('$uid/${p.basename(e.path)}') && e.lastModifiedSync().isBefore(cutoff)) {
        try { e.deleteSync(); n++; } catch (_) {}
      }
    }
    return n;
  }

  void wipeUser(String uid) {
    try {
      final dir = Directory(p.join(root, uid));
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {}
  }
}
