import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'backup.dart';
import 'style.dart';

const _maxBackupBytes = 16 * 1024 * 1024;

class BackupSheet extends StatefulWidget {
  final Journal store;
  const BackupSheet(this.store, {super.key});

  @override
  State<BackupSheet> createState() => _BackupSheetState();
}

class _BackupSheetState extends State<BackupSheet> {
  bool busy = false;
  String? message;

  Future<void> export() async {
    await run(() async {
      final bytes = utf8.encode(encodeBackup(widget.store));
      if (bytes.length > _maxBackupBytes) {
        throw const FormatException(
          'This backup exceeds the 16 MB file limit.',
        );
      }
      final destination = await FilePicker.saveFile(
        fileName: 'cadence-backup-${keyOf(widget.store.today)}.json',
        mimeType: 'application/json',
        bytes: bytes,
      );
      if (kIsWeb) {
        message = 'Backup download started.';
      } else if (destination != null) {
        message = 'Backup saved.';
      }
    }, 'Could not save the backup. Try choosing a different location.');
  }

  Future<void> import() async {
    await run(() async {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (file == null || !mounted) return;
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in file.readAsByteStream()) {
        if (bytes.length + chunk.length > _maxBackupBytes) {
          throw const FormatException('Choose a backup of 16 MB or less.');
        }
        bytes.add(chunk);
      }

      final backup = decodeBackup(utf8.decode(bytes.takeBytes()));
      if (!mounted) return;
      final replace = await confirm(
        context,
        'Replace your journal?',
        'This will replace your habits, check-ins and settings with the backup.',
        'Replace journal',
      );
      if (!replace || !mounted) return;

      final restored = await widget.store.replaceWith(backup);
      message = restored ? 'Backup restored.' : 'Could not restore the backup. Your journal is still on this device.';
    }, 'Could not open the backup. Save it on your device and try again.');
  }

  Future<void> run(Future<void> Function() action, String failure) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await action();
    } on FormatException catch (error) {
      message = error.source == null
          ? error.message
          : 'Choose a valid Cadence backup JSON file.';
    } catch (_) {
      message = failure;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Sheet(
      'Back up and restore',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          button(
            'Export backup',
            busy ? null : export,
            icon: LucideIcons.download,
          ),
          gap(10),
          button(
            'Import backup',
            busy ? null : import,
            primary: false,
            icon: LucideIcons.fileUp,
          ),
          if (busy || message != null) ...[
            gap(16),
            Semantics(
              liveRegion: true,
              child: Text(
                busy ? 'Working…' : message!,
                style: type(14, color: muted),
              ),
            ),
          ],
        ],
      ),
      canClose: !busy,
    ),
  );
}
