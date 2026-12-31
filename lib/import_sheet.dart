import 'dart:convert';

import 'package:file_picker/file_picker.dart';

import 'style.dart';
import 'habitkit.dart';
import 'editor.dart';

class ImportSheet extends StatefulWidget {
  final Journal store;
  const ImportSheet(this.store, {super.key});
  @override
  State<ImportSheet> createState() => _ImportSheetState();
}

class _ImportSheetState extends State<ImportSheet> {
  bool busy = false, removeExamples = true;
  HabitKitImport? preview;
  String? error;
  Future<void> pick() async {
    setState(() {
      busy = true;
      error = null;
      preview = null;
    });
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (file == null) return;
      if ((await file.length() ?? 0) > 16 * 1024 * 1024) {
        error = 'Choose an export smaller than 16 MB.';
        return;
      }
      final bytes = await file.readAsBytes();
      preview = HabitKitImport.parse(utf8.decode(bytes));
    } on FormatException catch (e) {
      error = e.source == null
          ? e.message
          : 'Choose a valid HabitKit JSON export.';
    } on TypeError {
      error = 'Some records have an unexpected format. Choose a HabitKit v2 export.';
    } catch (_) {
      error = 'Could not open this file. Save it on your device and try again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> apply() async {
    final store = widget.store;
    final prior = store.encode();
    setState(() => busy = true);
    preview!.merge(store, removeExamples: removeExamples);
    await store.save();
    if (store.saveError) {
      store.restore(prior);
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Could not save the import. Your previous journal has been restored.';
        });
      }
      return;
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final data = preview;
    final store = widget.store;
    final samples = store.habits.where((h) => h.sample).length;
    final known = {
      for (final h in [...store.habits, ...store.archived]) h.id,
    };
    final matches = data?.all.where((h) => known.contains(h.id)).length ?? 0;
    return Sheet(
      'Import from HabitKit',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (data == null) ...[
            const Icon(LucideIcons.fileJson, color: accent, size: 42),
            gap(16),
            Text(
              'Choose your HabitKit JSON export to review the habits and check-ins before saving. The file stays on this device.',
              style: type(14, color: muted, height: 1.55),
            ),
          ] else ...[
            Container(
              decoration: box(color: inset, r: 14),
              padding: const EdgeInsets.all(14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  for (final stat in [
                    (data.active.length, 'Active'),
                    (data.archived.length, 'Archived'),
                    (data.days, 'Check-ins'),
                  ])
                    Column(
                      children: [
                        Text(
                          '${stat.$1}',
                          style: type(22, weight: bold, color: accent),
                        ),
                        gap(3),
                        Text(stat.$2, style: type(12, color: muted)),
                      ],
                    ),
                ],
              ),
            ),
            gap(14),
            for (final h in data.active)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    habitBadge(h, size: 32),
                    gap(10),
                    Expanded(
                      child: Text(
                        h.name,
                        style: type(14),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    gap(6),
                    Text('${h.log.length} days', style: type(12, color: muted)),
                  ],
                ),
              ),
            gap(12),
            Text(
              matches > 0
                  ? '$matches matching habits will keep local edits. New dates and higher counts will be merged.'
                  : 'Your existing habits will be kept. Archived habits stay in Settings.',
              style: type(14, color: light, height: 1.5),
            ),
            gap(8),
            Text(
              'Each positive count marks one day. Original counts are preserved. Weekly targets appear alongside daily tracking. Reminders and categories won’t transfer.',
              style: type(13, color: muted, height: 1.5),
            ),
            if (samples > 0)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: removeExamples,
                onChanged: busy
                    ? null
                    : (v) => setState(() => removeExamples = v!),
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  'Remove $samples example habits and their history',
                  style: type(14),
                ),
              ),
          ],
          if (error != null) ...[
            gap(16),
            Text(error!, style: type(14, color: const Color(0xffff9c95))),
          ],
          gap(20),
          if (busy)
            const LinearProgressIndicator()
          else if (data == null)
            button('Choose JSON file', pick, icon: LucideIcons.fileUp)
          else ...[
            button('Import habits', apply, icon: LucideIcons.download),
            gap(9),
            button('Choose another file', pick, primary: false),
          ],
        ],
      ),
    );
  }
}

class ArchiveSheet extends StatelessWidget {
  final Journal store;
  const ArchiveSheet(this.store, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => Sheet(
      'Archived habits',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Tap a habit to see its history. Restore it to include it in your dashboard, widgets and reviews.',
            style: type(14, color: muted, height: 1.5),
          ),
          gap(16),
          for (final h in store.archived)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Tap(
                      onTap: () => modal(
                        context,
                        Details(h, store, store.today, archived: true),
                      ),
                      child: Row(
                        children: [
                          habitBadge(h, size: 37),
                          gap(10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  h.name,
                                  style: type(14, weight: semi),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  '${h.log.length} days',
                                  style: type(12, color: muted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  actionIcon(
                    LucideIcons.archiveRestore,
                    'Restore ${h.name}',
                    () {
                      store.archived.remove(h);
                      store.habits.add(h);
                      store.save();
                      if (store.archived.isEmpty) Navigator.pop(context);
                    },
                    color: accent,
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}
