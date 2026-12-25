import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/app_controller.dart';
import '../theme/ungravity_theme.dart';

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
        backgroundColor: UG.surface1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: UG.border),
        ),
        title: Text('New file', style: UG.sans(size: 16.5, weight: FontWeight.w600)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: UG.mono(size: 13),
          decoration: const InputDecoration(hintText: 'app.py or src/main.py'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: UG.sans(size: 13.5, color: UG.textSecondary)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            style: FilledButton.styleFrom(
              backgroundColor: UG.whiteBtn,
              foregroundColor: const Color(0xFF090A0D),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            ),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty) return;
    final dir = widget.controller.currentDir;
    final full = dir == '.' ? name : '$dir/$name';
    final err = await widget.controller.saveFile(full, '');
    if (mounted && err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  Future<void> _confirmDelete(String path) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: UG.surface1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: UG.border),
        ),
        title: Text('Delete file?', style: UG.sans(size: 16.5, weight: FontWeight.w600)),
        content: Text(path, style: UG.mono(size: 12.5, color: UG.textSecondary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel', style: UG.sans(size: 13.5, color: UG.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Delete', style: UG.sans(size: 13.5, color: UG.danger, weight: FontWeight.w600)),
          ),
        ],
      ),
    );
    if (ok == true) await widget.controller.deleteFile(path);
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
  }

  Color _fileIconColor(WorkspaceEntry f) {
    if (f.isDir) return UG.accent;
    final lower = f.name.toLowerCase();
    if (lower.endsWith('.py')) return const Color(0xFF60A5FA);
    if (lower.endsWith('.dart') || lower.endsWith('.ts') || lower.endsWith('.tsx')) {
      return UG.accent;
    }
    if (lower.endsWith('.js') || lower.endsWith('.jsx') || lower.endsWith('.json')) {
      return const Color(0xFFFBBF24);
    }
    if (lower.endsWith('.md') || lower.endsWith('.txt')) return UG.textSecondary;
    return UG.textMuted;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    _syncEditor();

    if (c.phase != RuntimePhase.live) {
      return ColoredBox(
        color: UG.bg,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.folder_outlined, size: 30, color: UG.textMuted),
                const SizedBox(height: 14),
                Text('Workspace offline', style: UG.sans(size: 16, weight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text(
                  'Wake the Kaggle GPU runtime to browse and edit /kaggle/working/project.',
                  textAlign: TextAlign.center,
                  style: UG.sans(size: 13.5, color: UG.textSecondary),
                ),
                if (!c.phase.isBusy) ...[
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: c.wakeAgent,
                    style: FilledButton.styleFrom(
                      backgroundColor: UG.whiteBtn,
                      foregroundColor: const Color(0xFF090A0D),
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                    ),
                    child: Text(
                      'Wake GPU T4 × 2',
                      style: UG.sans(size: 13.5, color: const Color(0xFF090A0D), weight: FontWeight.w600),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    if (c.openedFilePath != null) {
      return ColoredBox(
        color: UG.bgPure,
        child: Column(
          children: [
            Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: const BoxDecoration(
                color: UG.bg,
                border: Border(bottom: BorderSide(color: UG.borderSubtle)),
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_rounded, size: 19, color: UG.textPrimary),
                    onPressed: c.closeFile,
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: Text(
                      c.openedFilePath!,
                      overflow: TextOverflow.ellipsis,
                      style: UG.mono(size: 12.2, color: UG.inlineCodeText, weight: FontWeight.w500),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, size: 18, color: UG.textMuted),
                    onPressed: () => _confirmDelete(c.openedFilePath!),
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(width: 4),
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilledButton(
                      onPressed: c.fileSaving
                          ? null
                          : () async {
                              final err = await c.saveFile(c.openedFilePath!, _editorCtrl.text);
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(err ?? 'Saved ${c.openedFilePath}')),
                              );
                            },
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
                        minimumSize: const Size(0, 30),
                        backgroundColor: UG.whiteBtn,
                        foregroundColor: const Color(0xFF090A0D),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      ),
                      child: c.fileSaving
                          ? const SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF090A0D)),
                            )
                          : Text('Save', style: UG.sans(size: 12.5, color: const Color(0xFF090A0D), weight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: TextField(
                  controller: _editorCtrl,
                  maxLines: null,
                  expands: true,
                  keyboardType: TextInputType.multiline,
                  style: UG.mono(size: 12.5, height: 1.55, color: const Color(0xFFE5E7EB)),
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
        ),
      );
    }

    return ColoredBox(
      color: UG.bg,
      child: Column(
        children: [
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: const BoxDecoration(
              color: UG.bg,
              border: Border(bottom: BorderSide(color: UG.borderSubtle)),
            ),
            child: Row(
              children: [
                if (c.currentDir != '.')
                  IconButton(
                    icon: const Icon(Icons.arrow_upward_rounded, size: 18, color: UG.textSecondary),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      final parts = c.currentDir.split('/');
                      parts.removeLast();
                      c.loadFiles(parts.isEmpty ? '.' : parts.join('/'));
                    },
                  )
                else
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Icon(Icons.folder_outlined, size: 17, color: UG.textMuted),
                  ),
                Expanded(
                  child: Text(
                    'project/${c.currentDir == '.' ? '' : c.currentDir}',
                    overflow: TextOverflow.ellipsis,
                    style: UG.mono(size: 12, color: UG.textSecondary),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.add_rounded, size: 20, color: UG.textSecondary),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'New file',
                  onPressed: _newFileDialog,
                ),
                IconButton(
                  icon: const Icon(Icons.refresh_rounded, size: 18, color: UG.textSecondary),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Refresh',
                  onPressed: () => c.loadFiles(c.currentDir),
                ),
              ],
            ),
          ),
          Expanded(
            child: c.filesLoading
                ? const Center(child: CircularProgressIndicator(color: UG.textSecondary, strokeWidth: 2))
                : c.files.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.folder_open_outlined, size: 28, color: UG.textMuted),
                            const SizedBox(height: 10),
                            Text('Empty directory', style: UG.sans(size: 14, color: UG.textSecondary)),
                            const SizedBox(height: 14),
                            OutlinedButton(
                              onPressed: _newFileDialog,
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: UG.border),
                                foregroundColor: UG.textPrimary,
                                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                              ),
                              child: const Text('New file'),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 24),
                        itemCount: c.files.length,
                        separatorBuilder: (_, _) => const Divider(height: 1, indent: 48, color: UG.borderSubtle),
                        itemBuilder: (_, i) {
                          final f = c.files[i];
                          return InkWell(
                            onTap: () {
                              if (f.isDir) {
                                c.loadFiles(f.path);
                              } else {
                                c.openFile(f.path);
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                              child: Row(
                                children: [
                                  Icon(
                                    f.isDir ? Icons.folder_outlined : Icons.description_outlined,
                                    size: 18,
                                    color: _fileIconColor(f),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Text(
                                      f.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: UG.mono(
                                        size: 13,
                                        color: f.isDir ? UG.textPrimary : const Color(0xFFD1D5DB),
                                        weight: f.isDir ? FontWeight.w500 : FontWeight.w400,
                                      ),
                                    ),
                                  ),
                                  if (f.isDir)
                                    const Icon(Icons.chevron_right_rounded, size: 17, color: UG.textMuted)
                                  else
                                    Text(
                                      _formatSize(f.size),
                                      style: UG.mono(size: 11, color: UG.textMuted),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
