import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/app_controller.dart';
import '../theme/ungravity_theme.dart';
import '../widgets/brand_mark.dart';

class FilesTab extends StatefulWidget {
  final AppController controller;

  const FilesTab({super.key, required this.controller});

  @override
  State<FilesTab> createState() => _FilesTabState();
}

class _FilesTabState extends State<FilesTab> {
  final _editorCtrl = TextEditingController();
  String? _loadedPath;

  @override
  void dispose() {
    _editorCtrl.dispose();
    super.dispose();
  }

  void _syncEditor() {
    final c = widget.controller;
    if (c.openedFilePath != null && c.openedFilePath != _loadedPath) {
      _loadedPath = c.openedFilePath;
      _editorCtrl.text = c.openedFileContent;
    } else if (c.openedFilePath == null) {
      _loadedPath = null;
    }
  }

  Future<void> _newFileDialog() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: UG.surface2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: UG.border),
        ),
        title: Text('New File', style: UG.display(size: 17)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: UG.mono(size: 13),
          decoration: const InputDecoration(hintText: 'app.py or src/main.py'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            style: FilledButton.styleFrom(backgroundColor: UG.accent, foregroundColor: const Color(0xFF04131E)),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    final dir = widget.controller.currentDir;
    final full = dir == '.' ? name : '$dir/$name';
    final err = await widget.controller.saveFile(full, '');
    if (mounted && err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    _syncEditor();

    if (c.phase != RuntimePhase.live) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.folder_off_outlined, size: 36, color: UG.textMuted),
              const SizedBox(height: 12),
              Text('Workspace Offline', style: UG.display(size: 17)),
              const SizedBox(height: 4),
              Text(
                'Wake the Kaggle GPU agent to browse and edit /kaggle/working/project.',
                textAlign: TextAlign.center,
                style: UG.sans(size: 13, color: UG.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    if (c.openedFilePath != null) {
      return Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: const BoxDecoration(
              color: UG.surface1,
              border: Border(bottom: BorderSide(color: UG.borderSubtle)),
            ),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_rounded, size: 20),
                  onPressed: c.closeFile,
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    c.openedFilePath!,
                    overflow: TextOverflow.ellipsis,
                    style: UG.mono(size: 12.5, color: UG.accent, weight: FontWeight.w500),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, size: 19, color: UG.danger),
                  onPressed: () => c.deleteFile(c.openedFilePath!),
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(width: 4),
                FilledButton.icon(
                  onPressed: c.fileSaving
                      ? null
                      : () async {
                          final err = await c.saveFile(c.openedFilePath!, _editorCtrl.text);
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(err ?? 'Saved ${c.openedFilePath}')),
                          );
                        },
                  icon: c.fileSaving
                      ? const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF04131E)))
                      : const Icon(Icons.save_outlined, size: 15),
                  label: const Text('Save'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                    minimumSize: const Size(0, 32),
                    backgroundColor: UG.accent,
                    foregroundColor: const Color(0xFF04131E),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              color: const Color(0xFF0C1016),
              padding: const EdgeInsets.all(12),
              child: TextField(
                controller: _editorCtrl,
                maxLines: null,
                expands: true,
                keyboardType: TextInputType.multiline,
                style: UG.mono(size: 12.5, height: 1.5, color: const Color(0xFFE2E8F0)),
                decoration: const InputDecoration(
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: const BoxDecoration(
            color: UG.surface1,
            border: Border(bottom: BorderSide(color: UG.borderSubtle)),
          ),
          child: Row(
            children: [
              if (c.currentDir != '.')
                IconButton(
                  icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    final parts = c.currentDir.split('/');
                    parts.removeLast();
                    c.loadFiles(parts.isEmpty ? '.' : parts.join('/'));
                  },
                ),
              Expanded(
                child: Text(
                  '/project/${c.currentDir == '.' ? '' : c.currentDir}',
                  overflow: TextOverflow.ellipsis,
                  style: UG.mono(size: 12, color: UG.textSecondary),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.note_add_outlined, size: 19, color: UG.accent),
                visualDensity: VisualDensity.compact,
                onPressed: _newFileDialog,
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded, size: 19, color: UG.textSecondary),
                visualDensity: VisualDensity.compact,
                onPressed: () => c.loadFiles(c.currentDir),
              ),
            ],
          ),
        ),
        Expanded(
          child: c.filesLoading
              ? const Center(child: CircularProgressIndicator(color: UG.accent, strokeWidth: 2))
              : c.files.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.folder_open_rounded, size: 32, color: UG.textMuted),
                          const SizedBox(height: 8),
                          Text('Workspace is empty', style: UG.sans(size: 13.5, color: UG.textSecondary)),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: _newFileDialog,
                            icon: const Icon(Icons.add_rounded, size: 16),
                            label: const Text('Create first file'),
                            style: OutlinedButton.styleFrom(side: const BorderSide(color: UG.border)),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: c.files.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (_, i) {
                        final f = c.files[i];
                        return SurfaceCard(
                          onTap: () {
                            if (f.isDir) {
                              c.loadFiles(f.path);
                            } else {
                              c.openFile(f.path);
                            }
                          },
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                          radius: 10,
                          child: Row(
                            children: [
                              Icon(
                                f.isDir ? Icons.folder_rounded : Icons.insert_drive_file_outlined,
                                size: 18,
                                color: f.isDir ? UG.accent : UG.textSecondary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(f.name, style: UG.mono(size: 12.8)),
                              ),
                              if (!f.isDir)
                                Text(_formatSize(f.size), style: UG.mono(size: 11, color: UG.textMuted)),
                            ],
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}
