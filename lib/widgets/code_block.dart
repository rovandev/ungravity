import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/ungravity_theme.dart';

/// Authentic Antigravity-style full-bleed Markdown, inline code chips, numbered lists,
/// and syntax/diff code blocks with copy button.
class RichAgentText extends StatelessWidget {
  final String text;
  final bool streaming;

  const RichAgentText({
    super.key,
    required this.text,
    this.streaming = false,
  });

  @override
  Widget build(BuildContext context) {
    final segments = _parseFences(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int i = 0; i < segments.length; i++) ...[
          if (segments[i].isCode)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: CodeBlockCard(
                language: segments[i].lang,
                code: segments[i].content,
              ),
            )
          else if (segments[i].content.trim().isNotEmpty)
            _ProseBlock(
              text: segments[i].content,
              showCursor: streaming && i == segments.length - 1,
            ),
        ],
      ],
    );
  }
}

class _Segment {
  final bool isCode;
  final String lang;
  final String content;
  const _Segment({required this.isCode, required this.lang, required this.content});
}

List<_Segment> _parseFences(String raw) {
  final segments = <_Segment>[];
  final fenceRe = RegExp(r'```([a-zA-Z0-9_+-]*)\n?');
  var idx = 0;
  while (idx < raw.length) {
    final startMatch = fenceRe.firstMatch(raw.substring(idx));
    if (startMatch == null) {
      segments.add(_Segment(isCode: false, lang: '', content: raw.substring(idx)));
      break;
    }
    final openPos = idx + startMatch.start;
    if (openPos > idx) {
      segments.add(_Segment(isCode: false, lang: '', content: raw.substring(idx, openPos)));
    }
    final lang = startMatch.group(1) ?? '';
    final contentStart = idx + startMatch.end;
    final closePos = raw.indexOf('```', contentStart);
    if (closePos == -1) {
      segments.add(_Segment(isCode: true, lang: lang, content: raw.substring(contentStart)));
      break;
    }
    var body = raw.substring(contentStart, closePos);
    if (body.endsWith('\n')) body = body.substring(0, body.length - 1);
    segments.add(_Segment(isCode: true, lang: lang, content: body));
    idx = closePos + 3;
    if (idx < raw.length && raw[idx] == '\n') idx++;
  }
  return segments;
}

class _ProseBlock extends StatelessWidget {
  final String text;
  final bool showCursor;

  const _ProseBlock({required this.text, required this.showCursor});

  @override
  Widget build(BuildContext context) {
    final lines = text.trimRight().split('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int i = 0; i < lines.length; i++)
          _buildLine(lines[i], showCursor && i == lines.length - 1),
      ],
    );
  }

  Widget _buildLine(String line, bool trailingCursor) {
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('### ')) {
      return Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Text(
          trimmed.substring(4),
          style: UG.display(size: 15.5, weight: FontWeight.w600, color: UG.textPrimary),
        ),
      );
    }
    if (trimmed.startsWith('## ')) {
      return Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 5),
        child: Text(
          trimmed.substring(3),
          style: UG.display(size: 17, weight: FontWeight.w700, color: UG.textPrimary),
        ),
      );
    }
    if (trimmed.startsWith('# ')) {
      return Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(
          trimmed.substring(2),
          style: UG.display(size: 19, weight: FontWeight.w700, color: UG.textPrimary),
        ),
      );
    }

    final numMatch = RegExp(r'^(\d+\.)\s+(.*)$').firstMatch(trimmed);
    if (numMatch != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 3, bottom: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 24,
              child: Text(
                numMatch.group(1)!,
                style: UG.sans(size: 14.5, color: UG.textSecondary, height: 1.55),
              ),
            ),
            Expanded(
              child: SelectableText.rich(
                TextSpan(
                  children: [
                    ..._parseInline(numMatch.group(2)!),
                    if (trailingCursor) _cursorSpan(),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final isBullet = trimmed.startsWith('- ') || trimmed.startsWith('* ');
    if (isBullet) {
      return Padding(
        padding: const EdgeInsets.only(left: 4, top: 2.5, bottom: 2.5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 8.5, right: 10),
              child: CircleAvatar(radius: 2.3, backgroundColor: UG.textSecondary),
            ),
            Expanded(
              child: SelectableText.rich(
                TextSpan(
                  children: [
                    ..._parseInline(trimmed.substring(2)),
                    if (trailingCursor) _cursorSpan(),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(vertical: line.trim().isEmpty ? 4 : 2),
      child: SelectableText.rich(
        TextSpan(
          children: [
            ..._parseInline(line),
            if (trailingCursor) _cursorSpan(),
          ],
        ),
      ),
    );
  }

  TextSpan _cursorSpan() => const TextSpan(
        text: ' ▍',
        style: TextStyle(color: UG.accent, fontWeight: FontWeight.w700),
      );

  List<InlineSpan> _parseInline(String input) {
    final spans = <InlineSpan>[];
    final re = RegExp(r'(`[^`]+`|\*\*[^*]+\*\*|\*[^*]+\*)');
    var last = 0;
    for (final m in re.allMatches(input)) {
      if (m.start > last) {
        spans.add(TextSpan(
          text: input.substring(last, m.start),
          style: UG.sans(size: 14.5, color: UG.textPrimary, height: 1.55),
        ));
      }
      final tok = m.group(0)!;
      if (tok.startsWith('`')) {
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 1),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
            decoration: BoxDecoration(
              color: UG.codeInlineBg,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: UG.border, width: 0.7),
            ),
            child: Text(
              tok.substring(1, tok.length - 1),
              style: UG.mono(size: 12.2, color: UG.inlineCodeText, height: 1.15),
            ),
          ),
        ));
      } else if (tok.startsWith('**')) {
        spans.add(TextSpan(
          text: tok.substring(2, tok.length - 2),
          style: UG.sans(size: 14.5, color: Colors.white, weight: FontWeight.w600, height: 1.55),
        ));
      } else {
        spans.add(TextSpan(
          text: tok.substring(1, tok.length - 1),
          style: UG.sans(size: 14.5, color: UG.textPrimary, height: 1.55).copyWith(
            fontStyle: FontStyle.italic,
          ),
        ));
      }
      last = m.end;
    }
    if (last < input.length) {
      spans.add(TextSpan(
        text: input.substring(last),
        style: UG.sans(size: 14.5, color: UG.textPrimary, height: 1.55),
      ));
    }
    return spans;
  }
}

class CodeBlockCard extends StatefulWidget {
  final String language;
  final String code;

  const CodeBlockCard({super.key, required this.language, required this.code});

  @override
  State<CodeBlockCard> createState() => _CodeBlockCardState();
}

class _CodeBlockCardState extends State<CodeBlockCard> {
  bool _copied = false;

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.code));
    setState(() => _copied = true);
    Future.delayed(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDiff = widget.language.toLowerCase() == 'diff';
    final lines = widget.code.split('\n');

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: UG.bgPure,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: UG.border, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: const BoxDecoration(
              color: UG.surface1,
              border: Border(bottom: BorderSide(color: UG.borderSubtle, width: 1)),
            ),
            child: Row(
              children: [
                Text(
                  widget.language.isEmpty ? 'code' : widget.language.toLowerCase(),
                  style: UG.mono(size: 11, color: UG.textSecondary, weight: FontWeight.w500),
                ),
                const Spacer(),
                InkWell(
                  onTap: _copy,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _copied ? Icons.check_rounded : Icons.copy_rounded,
                          size: 13,
                          color: _copied ? UG.live : UG.textSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _copied ? 'Copied' : 'Copy',
                          style: UG.sans(
                            size: 11.5,
                            color: _copied ? UG.live : UG.textSecondary,
                            weight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(12),
            child: isDiff
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final l in lines)
                        Container(
                          color: l.startsWith('+')
                              ? UG.diffAdd.withValues(alpha: 0.12)
                              : l.startsWith('-')
                                  ? UG.diffDel.withValues(alpha: 0.12)
                                  : Colors.transparent,
                          child: Text(
                            l.isEmpty ? ' ' : l,
                            style: UG.mono(
                              size: 12,
                              color: l.startsWith('+')
                                  ? UG.diffAdd
                                  : l.startsWith('-')
                                      ? UG.diffDel
                                      : UG.textPrimary,
                            ),
                          ),
                        ),
                    ],
                  )
                : SelectableText(
                    widget.code,
                    style: UG.mono(size: 12, color: const Color(0xFFE5E7EB), height: 1.5),
                  ),
          ),
        ],
      ),
    );
  }
}
