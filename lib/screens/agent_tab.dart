import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/app_controller.dart';
import '../theme/ungravity_theme.dart';
import '../widgets/brand_mark.dart';
import '../widgets/code_block.dart';
import '../widgets/tool_card.dart';

/// Pixel-faithful Antigravity conversation & runtime boot experience.
class AgentTab extends StatefulWidget {
  final AppController controller;
  final VoidCallback onOpenFiles;
  final VoidCallback onOpenConsole;
  final VoidCallback onOpenSettings;

  const AgentTab({
    super.key,
    required this.controller,
    required this.onOpenFiles,
    required this.onOpenConsole,
    required this.onOpenSettings,
  });

  @override
  State<AgentTab> createState() => _AgentTabState();
}

class _AgentTabState extends State<AgentTab> {
  final _promptCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _promptCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _send([String? overrideText]) {
    final c = widget.controller;
    final text = overrideText ?? _promptCtrl.text.trim();
    if (text.isEmpty) return;
    if (c.phase != RuntimePhase.live) {
      if (c.phase == RuntimePhase.offline || c.phase == RuntimePhase.error) {
        c.wakeAgent();
      }
      return;
    }
    if (overrideText == null) _promptCtrl.clear();
    c.sendPrompt(text);
    Future.delayed(const Duration(milliseconds: 120), () {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent + 300,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _openModelPicker() {
    final c = widget.controller;
    showModalBottomSheet(
      context: context,
      backgroundColor: UG.surface1,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: UG.borderSubtle),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 10),
            Center(
              child: Container(
                width: 34,
                height: 3.5,
                decoration: BoxDecoration(color: UG.border, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 6),
              child: Row(
                children: [
                  Text('Select Model', style: UG.display(size: 16)),
                  const Spacer(),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      widget.onOpenSettings();
                    },
                    child: Text('Settings', style: UG.sans(size: 13, color: UG.textSecondary)),
                  ),
                ],
              ),
            ),
            for (final p in ModelPreset.defaults.where((m) => m.id != 'custom'))
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 18),
                leading: Icon(
                  Icons.auto_awesome_rounded,
                  size: 17,
                  color: (!c.settings.useExternalApi && c.settings.modelPresetId == p.id)
                      ? UG.accent
                      : UG.textMuted,
                ),
                title: Text(p.name, style: UG.sans(size: 14, weight: FontWeight.w500)),
                subtitle: Text(p.subtitle, style: UG.sans(size: 12, color: UG.textSecondary)),
                trailing: (!c.settings.useExternalApi && c.settings.modelPresetId == p.id)
                    ? const Icon(Icons.check_rounded, size: 18, color: UG.textBright)
                    : Text(p.sizeLabel, style: UG.mono(size: 11, color: UG.textMuted)),
                onTap: () {
                  c.saveSettings(c.settings.copyWith(modelPresetId: p.id, useExternalApi: false));
                  Navigator.pop(ctx);
                },
              ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 18),
              leading: Icon(
                Icons.cloud_outlined,
                size: 17,
                color: c.settings.useExternalApi ? UG.accent : UG.textMuted,
              ),
              title: Text(
                'DeepSeek V4.1-Flash 1214 (API)',
                style: UG.sans(size: 14, weight: FontWeight.w500),
              ),
              subtitle: Text(
                '763B uncensored · Runs tools on Kaggle',
                style: UG.sans(size: 12, color: UG.textSecondary),
              ),
              trailing: c.settings.useExternalApi
                  ? const Icon(Icons.check_rounded, size: 18, color: UG.textBright)
                  : Text('API', style: UG.mono(size: 11, color: UG.textMuted)),
              onTap: () {
                Navigator.pop(ctx);
                if (c.externalApiKey.isEmpty) {
                  widget.onOpenSettings();
                } else {
                  c.saveSettings(c.settings.copyWith(useExternalApi: true));
                }
              },
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
              child: Row(
                children: [
                  Text('Context Window', style: UG.sans(size: 13, color: UG.textSecondary)),
                  const Spacer(),
                  for (final ctxLen in [8192, 16384, 32768, 65536])
                    GestureDetector(
                      onTap: () {
                        c.saveSettings(c.settings.copyWith(ctxLen: ctxLen));
                        Navigator.pop(ctx);
                      },
                      child: Padding(
                        padding: const EdgeInsets.only(left: 14),
                        child: Text(
                          '${ctxLen ~/ 1024}K',
                          style: UG.mono(
                            size: 12.5,
                            color: c.settings.ctxLen == ctxLen ? UG.textBright : UG.textMuted,
                            weight: c.settings.ctxLen == ctxLen ? FontWeight.w700 : FontWeight.w400,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openQuickActions() {
    final c = widget.controller;
    showModalBottomSheet(
      context: context,
      backgroundColor: UG.surface1,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: UG.borderSubtle),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 34,
              height: 3.5,
              decoration: BoxDecoration(color: UG.border, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.bolt_rounded, color: UG.textSecondary, size: 20),
              title: Text(
                c.phase == RuntimePhase.live ? 'Stop Kaggle GPU' : 'Wake / Resume Kaggle GPU',
                style: UG.sans(size: 14),
              ),
              onTap: () {
                Navigator.pop(ctx);
                c.phase == RuntimePhase.live ? c.stopAgent() : c.wakeAgent();
              },
            ),
            ListTile(
              leading: const Icon(Icons.download_for_offline_outlined, color: UG.textSecondary, size: 20),
              title: Text(
                c.cacheBuilding ? 'Resume / Watch CPU Cache' : 'Cache Model on CPU (0 GPU hrs)',
                style: UG.sans(size: 14),
              ),
              subtitle: Text(
                c.cacheDatasetReady ? 'Verified ready in private dataset' : 'Updates same notebook on retry',
                style: UG.sans(size: 12, color: UG.textMuted),
              ),
              onTap: () {
                Navigator.pop(ctx);
                c.buildModelCacheDataset();
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 2, 18, 8),
              child: Text(
                '39 agent tools: Shell · Processes · Files · Multi-Patch · Git · Python · REST · Web Search · Playwright Browser (open/click/type/scroll/screenshot) · Todo · Memory',
                style: UG.sans(size: 11.8, color: UG.textMuted, height: 1.45),
              ),
            ),
            const Divider(),
            for (final qp in const [
              ('/browse', 'Open https://example.com in the browser, inspect elements, and take a screenshot.'),
              ('/search', 'Search the web for the latest info on '),
              ('/files', 'List workspace files and summarize the structure.'),
              ('/git', 'Check git_status and git_diff, then summarize all changes.'),
              ('/test', 'Run tests or syntax checks and fix any failures.'),
            ])
              ListTile(
                dense: true,
                leading: Text(qp.$1, style: UG.mono(size: 12.2, color: UG.inlineCodeText)),
                title: Text(qp.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: UG.sans(size: 12.8, color: UG.textSecondary)),
                onTap: () {
                  Navigator.pop(ctx);
                  _promptCtrl.text = qp.$2;
                  _promptCtrl.selection = TextSelection.collapsed(offset: _promptCtrl.text.length);
                },
              ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  String _relativeTime(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Column(
      children: [
        if (c.cacheBuilding) _buildCacheProgressBanner(c),
        Expanded(
          child: c.phase.isBusy
              ? _buildBootView(c)
              : c.messages.isNotEmpty
                  ? _buildThread(c)
                  : _buildMinimalEmpty(c),
        ),
        if (c.phase == RuntimePhase.error && c.errorMessage != null) _buildInlineError(c),
        _buildFloatingComposer(c),
      ],
    );
  }

  Widget _buildCacheProgressBanner(AppController c) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: const BoxDecoration(
        color: UG.bgPure,
        border: Border(bottom: BorderSide(color: UG.borderSubtle)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 1.6, color: UG.accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  c.cacheStatusText.isEmpty ? 'Caching model on CPU…' : c.cacheStatusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: UG.mono(size: 11.2, color: UG.textSecondary),
                ),
              ),
              Text('${(c.cacheProgress * 100).round()}%', style: UG.mono(size: 11, color: UG.textMuted)),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: c.cacheProgress > 0 ? c.cacheProgress : null,
              minHeight: 2,
              backgroundColor: UG.borderSubtle,
              color: UG.accent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInlineError(AppController c) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: UG.surface1,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: UG.danger.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(Icons.error_outline_rounded, size: 15, color: UG.diffDel),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 86),
              child: SingleChildScrollView(
                child: SelectableText(
                  c.errorMessage!,
                  style: UG.mono(size: 11, color: UG.diffDel, height: 1.35),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: () => c.wakeAgent(),
            child: Text('Resume', style: UG.sans(size: 12.2, color: UG.whiteBtn, weight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Widget _buildMinimalEmpty(AppController c) {
    final live = c.phase == RuntimePhase.live;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BrandLogo(size: 46),
            const SizedBox(height: 16),
            Text(
              live ? 'What should we build?' : 'UnGravity',
              style: UG.display(size: 21, weight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              live
                  ? '${c.settings.activePreset.name} · ${c.telemetry?.engine ?? "T4 × 2"}'
                  : '${c.settings.activePreset.name} · ${c.cacheDatasetReady ? "Cached" : "HF Download"} · T4 × 2',
              textAlign: TextAlign.center,
              style: UG.sans(size: 13.5, color: UG.textSecondary),
            ),
            const SizedBox(height: 22),
            if (!live)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FilledButton(
                    onPressed: () => c.wakeAgent(),
                    style: FilledButton.styleFrom(
                      backgroundColor: UG.whiteBtn,
                      foregroundColor: const Color(0xFF090A0D),
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                    ),
                    child: Text('Wake GPU', style: UG.sans(size: 13.5, weight: FontWeight.w600, color: const Color(0xFF090A0D))),
                  ),
                  if (!c.cacheDatasetReady) ...[
                    const SizedBox(width: 10),
                    OutlinedButton(
                      onPressed: c.cacheBuilding ? null : c.buildModelCacheDataset,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: UG.textPrimary,
                        side: const BorderSide(color: UG.border),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                      ),
                      child: Text(
                        c.cacheBuilding ? 'Caching…' : 'Cache CPU',
                        style: UG.sans(size: 13.5, weight: FontWeight.w500),
                      ),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBootView(AppController c) {
    final stage = c.phase.stageIndex;
    final steps = [
      'Update same Kaggle notebook',
      'Allocate GPU T4 × 2',
      c.cacheDatasetReady ? 'Load cached GGUF' : 'Resumable model download',
      'Encrypted tunnel handshake',
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 16),
      children: [
        Row(
          children: [
            StatusDot(phase: c.phase, size: 8),
            const SizedBox(width: 10),
            Text(c.phase.label, style: UG.display(size: 17.5)),
            const Spacer(),
            Text('${c.bootElapsedSec}s', style: UG.mono(size: 12, color: UG.textMuted)),
          ],
        ),
        const SizedBox(height: 6),
        Text(c.statusMessage, style: UG.sans(size: 13.5, color: UG.textSecondary)),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: c.bootProgress > 0 ? c.bootProgress : null,
            minHeight: 2.5,
            backgroundColor: UG.borderSubtle,
            color: UG.whiteBtn,
          ),
        ),
        const SizedBox(height: 20),
        for (int i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: i < stage
                      ? const Icon(Icons.check_rounded, size: 16, color: UG.diffAdd)
                      : i == stage
                          ? const Padding(
                              padding: EdgeInsets.all(2),
                              child: CircularProgressIndicator(strokeWidth: 1.8, color: UG.whiteBtn),
                            )
                          : const Icon(Icons.circle_outlined, size: 12, color: UG.textMuted),
                ),
                const SizedBox(width: 12),
                Text(
                  steps[i],
                  style: UG.sans(
                    size: 13.8,
                    color: i <= stage ? UG.textPrimary : UG.textMuted,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 20),
        const Divider(),
        const SizedBox(height: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 220),
          child: SingleChildScrollView(
            reverse: true,
            child: Text(
              c.bootLogs.isEmpty ? 'Waiting for Kaggle worker…' : c.bootLogs.join('\n'),
              style: UG.mono(size: 11, color: UG.textMuted, height: 1.5),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildThread(AppController c) {
    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      itemCount: c.messages.length,
      itemBuilder: (_, i) {
        final msg = c.messages[i];
        if (msg.role == MessageRole.user) {
          return Align(
            alignment: Alignment.centerRight,
            child: Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.84),
              margin: const EdgeInsets.only(bottom: 20, top: 6),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              decoration: BoxDecoration(
                color: UG.surface2,
                borderRadius: BorderRadius.circular(20),
              ),
              child: SelectableText(
                msg.content,
                style: UG.sans(size: 15, color: UG.textBright, height: 1.48),
              ),
            ),
          );
        }

        final editTools = msg.tools
            .where((t) =>
                (t.name == 'write_file' || t.name == 'patch_file' || t.name == 'multi_patch') &&
                t.status == ToolStatus.done)
            .toList();
        final added = editTools.fold<int>(0, (s, t) => s + t.linesAdded);
        final removed = editTools.fold<int>(0, (s, t) => s + t.linesRemoved);
        final runningCount = msg.tools.where((t) => t.status == ToolStatus.running).length;

        return Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final t in msg.tools) ToolExecutionCard(tool: t),
              if (msg.content.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: RichAgentText(text: msg.content, streaming: msg.streaming),
                )
              else if (msg.streaming && msg.tools.isEmpty)
                Text('Thinking…', style: UG.sans(size: 14.2, color: UG.textMuted)),

              if (msg.error != null) ...[
                const SizedBox(height: 8),
                SelectableText(msg.error!, style: UG.mono(size: 11.5, color: UG.diffDel)),
              ],

              // Exact Antigravity "4 files changed +47 -23 › [Review]" bar
              if (editTools.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(
                    color: UG.surface1,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: UG.surface3),
                  ),
                  child: Row(
                    children: [
                      Text(
                        '${editTools.length} ${editTools.length == 1 ? "file" : "files"} changed',
                        style: UG.sans(size: 13.5, color: const Color(0xFFD4D4D8)),
                      ),
                      const SizedBox(width: 9),
                      if (added > 0)
                        Text('+$added', style: UG.mono(size: 12.5, color: UG.diffAdd, weight: FontWeight.w500)),
                      if (added > 0 && removed > 0) const SizedBox(width: 6),
                      if (removed > 0)
                        Text('-$removed', style: UG.mono(size: 12.5, color: UG.diffDel, weight: FontWeight.w500)),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right_rounded, size: 16, color: UG.textMuted),
                      const Spacer(),
                      InkWell(
                        onTap: widget.onOpenFiles,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5.5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1C1C20),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFF2E2E35)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.description_outlined, size: 13.5, color: UG.textBright),
                              const SizedBox(width: 5.5),
                              Text('Review', style: UG.sans(size: 12.5, color: UG.textBright, weight: FontWeight.w500, height: 1.1)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              if (runningCount > 0) ...[
                const SizedBox(height: 12),
                Text(
                  '$runningCount ${runningCount == 1 ? "task" : "tasks"} running',
                  style: UG.sans(size: 13.5, color: UG.textSecondary),
                ),
              ],

              if (!msg.streaming) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    InkWell(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: msg.content));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Copied')),
                        );
                      },
                      borderRadius: BorderRadius.circular(6),
                      child: const Padding(
                        padding: EdgeInsets.all(3),
                        child: Icon(Icons.copy_all_outlined, size: 16.5, color: UG.textMuted),
                      ),
                    ),
                    const SizedBox(width: 11),
                    const Icon(Icons.thumb_up_outlined, size: 15.5, color: UG.textMuted),
                    const SizedBox(width: 13),
                    const Icon(Icons.thumb_down_outlined, size: 15.5, color: UG.textMuted),
                    const SizedBox(width: 14),
                    Text(_relativeTime(msg.timestamp), style: UG.sans(size: 12.5, color: UG.textMuted)),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  /// Exact Antigravity floating rounded dark composer pill.
  Widget _buildFloatingComposer(AppController c) {
    final live = c.phase == RuntimePhase.live;
    final busy = c.isGenerating;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Container(
        decoration: BoxDecoration(
          color: UG.composerBg,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: UG.border, width: 1),
        ),
        padding: const EdgeInsets.fromLTRB(18, 14, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _promptCtrl,
              minLines: 1,
              maxLines: 5,
              style: UG.sans(size: 16, color: UG.textBright, height: 1.4),
              textInputAction: TextInputAction.newline,
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.only(bottom: 12),
                hintText: 'Ask anything, @ to mention, / for actions',
                hintStyle: UG.sans(size: 16, color: UG.textMuted, height: 1.4),
              ),
            ),
            Row(
              children: [
                InkWell(
                  onTap: _openQuickActions,
                  borderRadius: BorderRadius.circular(18),
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(Icons.add_rounded, size: 22, color: UG.textSecondary),
                  ),
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: InkWell(
                    onTap: _openModelPicker,
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ShaderMask(
                            shaderCallback: (bounds) => const LinearGradient(
                              colors: [Color(0xFF60A5FA), Color(0xFF34D399), Color(0xFFFBBF24)],
                            ).createShader(bounds),
                            child: const Icon(Icons.auto_awesome_rounded, size: 15, color: Colors.white),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              c.settings.activeModelDisplayName,
                              overflow: TextOverflow.ellipsis,
                              style: UG.sans(size: 13.5, color: const Color(0xFFD4D4D8), weight: FontWeight.w500, height: 1.1),
                            ),
                          ),
                          const SizedBox(width: 2),
                          const Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: UG.textMuted),
                        ],
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                InkWell(
                  onTap: () {
                    final next = !c.settings.autoStopOnLeave;
                    c.saveSettings(c.settings.copyWith(autoStopOnLeave: next));
                  },
                  borderRadius: BorderRadius.circular(18),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(
                      c.settings.autoStopOnLeave ? Icons.verified_user_outlined : Icons.gpp_maybe_outlined,
                      size: 19,
                      color: c.settings.autoStopOnLeave ? UG.textSecondary : UG.warn,
                    ),
                  ),
                ),
                InkWell(
                  onTap: widget.onOpenConsole,
                  borderRadius: BorderRadius.circular(18),
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(Icons.terminal_rounded, size: 19.5, color: UG.textSecondary),
                  ),
                ),
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: () {
                    if (busy) {
                      c.stopGeneration();
                    } else if (live) {
                      _send();
                    } else if (!c.phase.isBusy) {
                      c.wakeAgent();
                    }
                  },
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: busy ? UG.danger : UG.whiteBtn,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      busy
                          ? Icons.stop_rounded
                          : live
                              ? Icons.arrow_upward_rounded
                              : Icons.bolt_rounded,
                      size: 19,
                      color: busy ? Colors.white : const Color(0xFF09090B),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
