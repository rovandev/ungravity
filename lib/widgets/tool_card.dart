import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../theme/ungravity_theme.dart';

class ToolExecutionCard extends StatefulWidget {
  final ToolEvent tool;

  const ToolExecutionCard({super.key, required this.tool});

  @override
  State<ToolExecutionCard> createState() => _ToolExecutionCardState();
}

class _ToolExecutionCardState extends State<ToolExecutionCard> {
  bool _expanded = false;

  IconData _iconFor(String name) {
    switch (name) {
      case 'read_file':
        return Icons.description_outlined;
      case 'write_file':
        return Icons.edit_document;
      case 'patch_file':
        return Icons.difference_outlined;
      case 'list_files':
        return Icons.folder_open_rounded;
      case 'search_text':
        return Icons.search_rounded;
      case 'run_command':
        return Icons.terminal_rounded;
      default:
        return Icons.build_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tool;
    final isRunning = t.status == ToolStatus.running;
    final isFailed = t.status == ToolStatus.failed;
    final accentColor = isRunning
        ? UG.warn
        : isFailed
            ? UG.danger
            : UG.live;

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: UG.surface1,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: UG.border, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: t.output.isEmpty ? null : () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(_iconFor(t.name), size: 13.5, color: accentColor),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t.name,
                          style: UG.mono(
                            size: 11.5,
                            color: UG.textPrimary,
                            weight: FontWeight.w600,
                            height: 1.15,
                          ),
                        ),
                        if (t.summary.isNotEmpty)
                          Text(
                            t.summary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UG.mono(size: 11, color: UG.textSecondary, height: 1.25),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (isRunning)
                    const SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(strokeWidth: 1.8, color: UG.warn),
                    )
                  else ...[
                    if (t.durationMs > 0)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Text(
                          t.durationMs >= 1000
                              ? '${(t.durationMs / 1000).toStringAsFixed(1)}s'
                              : '${t.durationMs}ms',
                          style: UG.mono(size: 10.5, color: UG.textMuted),
                        ),
                      ),
                    Icon(
                      isFailed ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
                      size: 14,
                      color: accentColor,
                    ),
                    if (t.output.isNotEmpty) ...[
                      const SizedBox(width: 4),
                      Icon(
                        _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                        size: 16,
                        color: UG.textMuted,
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
          if (_expanded && t.output.isNotEmpty)
            Container(
              constraints: const BoxConstraints(maxHeight: 220),
              padding: const EdgeInsets.all(10),
              decoration: const BoxDecoration(
                color: Color(0xFF0A0E14),
                border: Border(top: BorderSide(color: UG.borderSubtle, width: 1)),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  t.output,
                  style: UG.mono(
                    size: 11.2,
                    color: isFailed ? const Color(0xFFFDA4AF) : const Color(0xFFCBD5E1),
                    height: 1.4,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
