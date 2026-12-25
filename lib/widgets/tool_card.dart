import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../theme/ungravity_theme.dart';

/// Ultra-clean flat Antigravity-style collapsible tool call line (no heavy boxed borders).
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
        return Icons.edit_outlined;
      case 'patch_file':
        return Icons.difference_outlined;
      case 'list_files':
        return Icons.folder_outlined;
      case 'search_text':
        return Icons.search_rounded;
      case 'run_command':
        return Icons.terminal_rounded;
      default:
        return Icons.handyman_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tool;
    final running = t.status == ToolStatus.running;
    final failed = t.status == ToolStatus.failed;
    final hasDiff = t.linesAdded > 0 || t.linesRemoved > 0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: t.output.isEmpty ? null : () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              child: Row(
                children: [
                  if (running)
                    const SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(strokeWidth: 1.6, color: UG.textSecondary),
                    )
                  else
                    Icon(
                      _iconFor(t.name),
                      size: 14.5,
                      color: failed ? UG.diffDel : UG.textMuted,
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: RichText(
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      text: TextSpan(
                        children: [
                          TextSpan(
                            text: t.name,
                            style: UG.sans(
                              size: 12.8,
                              color: failed ? UG.diffDel : UG.textSecondary,
                              weight: FontWeight.w500,
                            ),
                          ),
                          if (t.summary.isNotEmpty)
                            TextSpan(
                              text: '  ${t.summary}',
                              style: UG.mono(size: 11.4, color: UG.textMuted),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (hasDiff) ...[
                    if (t.linesAdded > 0)
                      Text(' +${t.linesAdded}', style: UG.mono(size: 11, color: UG.diffAdd)),
                    if (t.linesRemoved > 0)
                      Text(' -${t.linesRemoved}', style: UG.mono(size: 11, color: UG.diffDel)),
                  ] else if (!running && t.durationMs > 0)
                    Text(
                      t.durationMs >= 1000
                          ? ' ${(t.durationMs / 1000).toStringAsFixed(1)}s'
                          : ' ${t.durationMs}ms',
                      style: UG.mono(size: 10.5, color: UG.textMuted),
                    ),
                  if (t.output.isNotEmpty) ...[
                    const SizedBox(width: 4),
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
          if (_expanded && t.output.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(left: 20, top: 2, bottom: 6),
              constraints: const BoxConstraints(maxHeight: 200),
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
