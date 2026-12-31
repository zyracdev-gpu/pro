import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'admin.dart';
import 'rules.dart';
import 'screens.dart';
import 'store.dart';

void _say(BuildContext c, String text) {
  if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 6)));
}

Future<void> downloadBackup(BuildContext context, Store s) async {
  if (!await ownerPin(context, s, 'Download backup')) return;
  final bytes = Uint8List.fromList(utf8.encode(makeBackup(s.db, s.sb.auth.currentUser!.id, DateTime.now())));
  final name = 'hajri-backup-${DateTime.now().toIso8601String().substring(0, 16).replaceAll(':', '-')}.json';
  final path = await FilePicker.platform.saveFile(fileName: name, bytes: bytes);
  if (path == null) {
    if (context.mounted) _say(context, 'Backup was not saved');
    return;
  }
  s.log('Owner', 'Exported a full backup');
  await s.changed();
  if (context.mounted) _say(context, 'Backup saved: $name');
}

Future<void> restoreBackup(BuildContext context, Store s) async {
  if (!await ownerPin(context, s, 'Restore backup')) return;
  final picked = await FilePicker.platform.pickFiles(withData: true);
  final bytes = picked?.files.single.bytes;
  if (bytes == null || !context.mounted) return;
  final backup = readBackup(utf8.decode(bytes, allowMalformed: true), s.sb.auth.currentUser!.id);
  if (backup.data == null) return _say(context, backup.error!);
  final count = (backup.data!['students'] as List).length;
  if (!await confirm(context, 'Replace the current class data with this backup of $count students? Changes made after the backup will be lost.')) return;
  // Get the newest online version first, so the restore is saved on top of it.
  if (!await s.syncNow()) {
    if (context.mounted) _say(context, 'Connect to the internet to restore');
    return;
  }
  s.db = backup.data!;
  s.log('Owner', 'Restored a backup of $count students');
  await s.changed();
  final ok = await s.syncNow();
  if (context.mounted) _say(context, ok ? 'Restored and saved online' : 'Restored on this phone. It will upload when online');
}
