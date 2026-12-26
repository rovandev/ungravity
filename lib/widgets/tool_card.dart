import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../theme/ungravity_theme.dart';

/// Ultra-clean flat Antigravity-style collapsible tool row supporting all 39 agent tools,
/// inline browser screenshot thumbnails, and structured todo checklists.
class ToolExecutionCard extends StatefulWidget {
  final ToolEvent tool;

  const ToolExecutionCard({super.key, required this.tool});

  @override
  State<ToolExecutionCard> createState() => _ToolExecutionCardState();
}

class _ToolExecutionCardState extends State<ToolExecutionCard> {
  bool _expanded = false;
  Uint8List? _cachedImg;

  @override
  void initState() {
    super.initState();
    _decodeImg();
  }

  @override
  void didUpdateWidget(covariant ToolExecutionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tool.imageBase64 != widget.tool.imageBase64) {
      _decodeImg();
    }
  }

  void _decodeImg() {
    final raw = widget.tool.imageBase64;
    if (raw == null || raw.isEmpty) {
      _cachedImg = null;
      return;
    }
    try {
      _cachedImg = base64Decode(raw);
    } catch (_) {
      _cachedImg = null;
    }
  }

  IconData _iconFor(String name) {
    switch (name) {
      case 'read_file':
      case 'file_info':
        return Icons.description_outlined;
      case 'write_file':
        return Icons.edit_outlined;
      case 'patch_file':
      case 'multi_patch':
        return Icons.difference_outlined;
      case 'delete_path':
        return Icons.delete_outline_rounded;
      case 'move_path':
        return Icons.drive_file_move_outlined;
      case 'list_files':
      case 'find_files':
        return Icons.folder_outlined;
      case 'search_text':
      case 'web_search':
        return Icons.search_rounded;
      case 'run_command':
      case 'start_process':
      case 'process_status':
      case 'kill_process':
        return Icons.terminal_rounded;
      case 'python_exec':
        return Icons.code_rounded;
      case 'system_info':
        return Icons.memory_rounded;
      case 'git_status':
      case 'git_diff':
      case 'git_commit':
      case 'git_log':
        return Icons.account_tree_outlined;
      case 'fetch_url':
      case 'http_request':
      case 'download_file':
        return Icons.public_rounded;
      case 'browser_open':
      case 'browser_back':
      case 'browser_close':
        return Icons.language_rounded;
      case 'browser_click':
        return Icons.touch_app_outlined;
      case 'browser_type':
      case 'browser_press':
        return Icons.keyboard_outlined;
      case 'browser_scroll':
        return Icons.swap_vert_rounded;
      case 'browser_select':
        return Icons.list_alt_outlined;
      case 'browser_eval':
        return Icons.javascript_rounded;
      case 'browser_extract':
        return Icons.article_outlined;
      case 'browser_screenshot':
        return Icons.photo_camera_outlined;
      case 'todo_write':
      case 'todo_read':
        return Icons.checklist_rounded;
      case 'memory_save':
      case 'memory_search':
        return Icons.bookmark_border_rounded;
      default:
        return Icons.handyman_outlined;
    }
  }

  void _openImageViewer(BuildContext context, Uint8List bytes) {
    showDialog(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => GestureDetector(
        onTap: () => Navigator.pop(ctx),
        child: Dialog.fullscreen(
          backgroundColor: Colors.black,
          child: SafeArea(
            child: Stack(
              children: [
                InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 4.0,
                  child: Center(child: Image.memory(bytes, fit: BoxFit.contain)),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white, size: 24),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tool;
    final running = t.status == ToolStatus.running;
    final failed = t.status == ToolStatus.failed;
    final hasDiff = t.linesAdded > 0 || t.linesRemoved > 0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: t.output.isEmpty ? null : () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
              child: Row(
                children: [
                  if (running)
                    const SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(strokeWidth: 1.5, color: UG.textSecondary),
                    )
                  else
                    Icon(
                      _iconFor(t.name),
                      size: 14.5,
                      color: failed ? UG.diffDel : UG.textMuted,
                    ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: RichText(
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      text: TextSpan(
                        children: [
                          TextSpan(
                            text: t.name,
                            style: UG.sans(
                              size: 13,
                              color: failed ? UG.diffDel : UG.textSecondary,
                              weight: FontWeight.w500,
                              height: 1.2,
                            ),
                          ),
                          if (t.summary.isNotEmpty)
                            TextSpan(
                              text: '  ${t.summary}',
                              style: UG.mono(size: 11.4, color: UG.textMuted, height: 1.2),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (hasDiff) ...[
                    if (t.linesAdded > 0)
                      Text(' +${t.linesAdded}', style: UG.mono(size: 11.2, color: UG.diffAdd)),
                    if (t.linesRemoved > 0)
                      Text(' -${t.linesRemoved}', style: UG.mono(size: 11.2, color: UG.diffDel)),
                  ] else if (!running && t.durationMs > 0)
                    Text(
                      t.durationMs >= 1000
                          ? ' ${(t.durationMs / 1000).toStringAsFixed(1)}s'
                          : ' ${t.durationMs}ms',
                      style: UG.mono(size: 10.5, color: UG.textMuted),
                    ),
                  if (t.output.isNotEmpty) ...[
                    const SizedBox(width: 3),
                    Icon(
                      _expanded ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_right_rounded,
                      size: 15,
                      color: UG.textMuted,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_cachedImg != null)
            Padding(
              padding: const EdgeInsets.only(left: 22, top: 4, bottom: 6),
              child: GestureDetector(
                onTap: () => _openImageViewer(context, _cachedImg!),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: UG.border),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: Image.memory(_cachedImg!, fit: BoxFit.cover, width: double.infinity),
                  ),
                ),
              ),
            ),
          if (_expanded && t.output.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(left: 22, top: 2, bottom: 6),
              constraints: const BoxConstraints(maxHeight: 220),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: UG.bgPure,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: UG.borderSubtle),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  t.output,
                  style: UG.mono(
                    size: 11.2,
                    color: failed ? UG.diffDel : UG.textSecondary,
                    height: 1.45,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
