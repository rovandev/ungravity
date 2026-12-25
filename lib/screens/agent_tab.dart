import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/app_controller.dart';
import '../theme/ungravity_theme.dart';
import '../widgets/brand_mark.dart';
import '../widgets/code_block.dart';
import '../widgets/tool_card.dart';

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
        side: BorderSide(color: UG.border),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(color: UG.border, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Text('Model & Runtime', style: UG.display(size: 16.5)),
                  const Spacer(),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      widget.onOpenSettings();
                    },
                    child: Text('All settings', style: UG.sans(size: 12.5, color: UG.accent)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              for (final p in ModelPreset.defaults.where((m) => m.id != 'custom')) ...[
                InkWell(
                  onTap: () {
                    c.saveSettings(c.settings.copyWith(modelPresetId: p.id));
                    Navigator.pop(ctx);
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    decoration: BoxDecoration(
                      color: c.settings.modelPresetId == p.id ? UG.surface3 : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: c.settings.modelPresetId == p.id ? UG.border : UG.borderSubtle,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.auto_awesome_rounded,
                          size: 16,
                          color: c.settings.modelPresetId == p.id ? UG.accent : UG.textMuted,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p.name, style: UG.sans(size: 13.5, weight: FontWeight.w600)),
                              Text(p.subtitle, style: UG.sans(size: 11.8, color: UG.textSecondary)),
                            ],
                          ),
                        ),
                        if (c.settings.modelPresetId == p.id)
                          const Icon(Icons.check_rounded, size: 18, color: UG.accent),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Text('Context:', style: UG.sans(size: 12.5, color: UG.textSecondary)),
                  const Spacer(),
                  for (final ctxLen in [8192, 16384, 32768, 65536])
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: ChoiceChip(
                        label: Text('${ctxLen ~/ 1024}K', style: UG.mono(size: 11)),
                        selected: c.settings.ctxLen == ctxLen,
                        selectedColor: UG.surface3,
                        backgroundColor: UG.bg,
                        side: BorderSide(color: c.settings.ctxLen == ctxLen ? UG.accent : UG.border),
                        onSelected: (_) {
                          c.saveSettings(c.settings.copyWith(ctxLen: ctxLen));
                          Navigator.pop(ctx);
                        },
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                ],
              ),
            ],
          ),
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
        side: BorderSide(color: UG.border),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.rocket_launch_outlined, color: UG.accent, size: 20),
                title: Text(c.phase == RuntimePhase.live ? 'Stop Kaggle GPU' : 'Wake Kaggle GPU T4 × 2', style: UG.sans(size: 14)),
                onTap: () {
                  Navigator.pop(ctx);
                  if (c.phase == RuntimePhase.live) {
                    c.stopAgent();
                  } else {
                    c.wakeAgent();
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.bolt_rounded, color: UG.live, size: 20),
                title: Text('Pre-cache model on CPU (0 GPU hrs)', style: UG.sans(size: 14)),
                subtitle: Text(c.cacheDatasetReady ? 'Dataset already ready' : 'One-time setup for ~45s startups', style: UG.sans(size: 11.5, color: UG.textSecondary)),
                onTap: () {
                  Navigator.pop(ctx);
                  c.buildModelCacheDataset();
                },
              ),
              ListTile(
                leading: const Icon(Icons.folder_open_outlined, color: UG.textSecondary, size: 20),
                title: Text('Inspect workspace files', style: UG.sans(size: 14)),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onOpenFiles();
                },
              ),
              ListTile(
                leading: const Icon(Icons.terminal_rounded, color: UG.textSecondary, size: 20),
                title: Text('Open bash console & GPU telemetry', style: UG.sans(size: 14)),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onOpenConsole();
                },
              ),
              const Divider(),
              for (final qp in const [
                ('/files', 'List workspace files and explain the structure.'),
                ('/plan', 'Create a concise implementation plan before editing files.'),
                ('/test', 'Run tests or syntax checks and fix any failures.'),
              ])
                ListTile(
                  dense: true,
                  leading: Text(qp.$1, style: UG.mono(size: 12.5, color: UG.accent, weight: FontWeight.w600)),
                  title: Text(qp.$2, style: UG.sans(size: 12.8, color: UG.textSecondary)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _promptCtrl.text = qp.$2;
                  },
                ),
            ],
          ),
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

  Widget _buildInlineError(AppController c) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: UG.dangerSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: UG.danger.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(Icons.error_outline_rounded, size: 16, color: UG.danger),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 90),
              child: SingleChildScrollView(
                child: SelectableText(
                  c.errorMessage!,
                  style: UG.mono(size: 11, color: const Color(0xFFFDA4AF), height: 1.35),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: c.wakeAgent,
            child: Text('Retry', style: UG.sans(size: 12, color: UG.textPrimary, weight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Widget _buildMinimalEmpty(AppController c) {
    final live = c.phase == RuntimePhase.live;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BrandLogo(size: 48),
            const SizedBox(height: 16),
            Text(
              live ? 'What should we build?' : 'UnGravity',
              style: UG.display(size: 22, weight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              live
                  ? '${c.settings.activePreset.name} · ${c.telemetry?.engine ?? "T4 × 2"} · ${(c.settings.ctxLen ~/ 1024)}K ctx'
                  : 'Private uncensored agent on Kaggle T4 × 2 (32 GB VRAM)',
              textAlign: TextAlign.center,
              style: UG.sans(size: 13.5, color: UG.textSecondary),
            ),
            const SizedBox(height: 22),
            if (!live) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: c.wakeAgent,
                    icon: const Icon(Icons.bolt_rounded, size: 18),
                    label: const Text('Wake GPU'),
                    style: FilledButton.styleFrom(
                      backgroundColor: UG.whiteBtn,
                      foregroundColor: const Color(0xFF090A0D),
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                    ),
                  ),
                  if (!c.cacheDatasetReady) ...[
                    const SizedBox(width: 10),
                    OutlinedButton(
                      onPressed: c.cacheBuilding ? null : c.buildModelCacheDataset,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: UG.textPrimary,
                        side: const BorderSide(color: UG.border),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                      ),
                      child: Text(
                        c.cacheBuilding ? 'Caching…' : 'Cache CPU',
                        style: UG.sans(size: 13, weight: FontWeight.w500),
                      ),
                    ),
                  ],
                ],
              ),
              if (c.cacheBuilding && c.cacheStatusText.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(c.cacheStatusText, style: UG.mono(size: 11, color: UG.textMuted)),
              ],
            ] else ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  _ghostPill('List files', () => _send('List files in /kaggle/working/project')),
                  _ghostPill('Build FastAPI app', () => _send('Create a clean FastAPI todo app with tests and run pytest.')),
                  _ghostPill('Check GPU', () => _send('Run nvidia-smi and report VRAM usage.')),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _ghostPill(String label, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: UG.surface1,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: UG.border),
          ),
          child: Text(label, style: UG.sans(size: 12.8, color: UG.textSecondary)),
        ),
      );

  Widget _buildBootView(AppController c) {
    final stage = c.phase.stageIndex;
    final steps = [
      'Push worker to Kaggle',
      'Allocate GPU T4 × 2 (32 GB)',
      c.cacheDatasetReady ? 'Load cached GGUF' : 'Download & load GGUF',
      'Encrypted tunnel handshake',
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 28, 18, 16),
      children: [
        Row(
          children: [
            StatusDot(phase: c.phase, size: 9),
            const SizedBox(width: 10),
            Text(c.phase.label, style: UG.display(size: 18)),
            const Spacer(),
            Text('${c.bootElapsedSec}s', style: UG.mono(size: 12.5, color: UG.textSecondary)),
          ],
        ),
        const SizedBox(height: 6),
        Text(c.statusMessage, style: UG.sans(size: 13.5, color: UG.textSecondary)),
        const SizedBox(height: 20),
        for (int i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: i < stage
                      ? const Icon(Icons.check_circle_rounded, size: 18, color: UG.live)
                      : i == stage
                          ? const Padding(
                              padding: EdgeInsets.all(2),
                              child: CircularProgressIndicator(strokeWidth: 2, color: UG.accent),
                            )
                          : const Icon(Icons.circle_outlined, size: 16, color: UG.textMuted),
                ),
                const SizedBox(width: 12),
                Text(
                  steps[i],
                  style: UG.sans(
                    size: 14,
                    color: i <= stage ? UG.textPrimary : UG.textMuted,
                    weight: i == stage ? FontWeight.w500 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: UG.bgPure,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: UG.border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 190),
            child: SingleChildScrollView(
              reverse: true,
              child: Text(
                c.bootLogs.isEmpty ? 'Waiting for Kaggle worker...' : c.bootLogs.join('\n'),
                style: UG.mono(size: 11, color: UG.textSecondary, height: 1.45),
              ),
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
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.85),
              margin: const EdgeInsets.only(bottom: 18, top: 4),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: UG.surface2,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: UG.border),
              ),
              child: SelectableText(msg.content, style: UG.sans(size: 14.2, height: 1.45)),
            ),
          );
        }

        // Compute Antigravity-style file changes summary bar
        final editTools = msg.tools
            .where((t) => (t.name == 'write_file' || t.name == 'patch_file') && t.status == ToolStatus.done)
            .toList();
        final added = editTools.fold<int>(0, (s, t) => s + t.linesAdded);
        final removed = editTools.fold<int>(0, (s, t) => s + t.linesRemoved);
        final runningCount = msg.tools.where((t) => t.status == ToolStatus.running).length;

        return Padding(
          padding: const EdgeInsets.only(bottom: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Subtle tool cards above text
              for (final t in msg.tools) ToolExecutionCard(tool: t),
              if (msg.content.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: RichAgentText(text: msg.content, streaming: msg.streaming),
                )
              else if (msg.streaming && msg.tools.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text('Thinking…', style: UG.sans(size: 13.5, color: UG.textMuted)),
                ),

              if (msg.error != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: UG.dangerSoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: UG.danger.withValues(alpha: 0.3)),
                  ),
                  child: SelectableText(msg.error!, style: UG.mono(size: 11.5, color: const Color(0xFFFDA4AF))),
                ),
              ],

              // Signature Antigravity "N files changed +A -R › [Review]" bar!
              if (editTools.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: UG.surface1,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: UG.border),
                  ),
                  child: Row(
                    children: [
                      Text(
                        '${editTools.length} ${editTools.length == 1 ? "file" : "files"} changed',
                        style: UG.sans(size: 13, color: UG.textSecondary, weight: FontWeight.w500),
                      ),
                      const SizedBox(width: 8),
                      if (added > 0)
                        Text('+$added', style: UG.mono(size: 12, color: UG.diffAdd, weight: FontWeight.w500)),
                      if (added > 0 && removed > 0) const SizedBox(width: 5),
                      if (removed > 0)
                        Text('-$removed', style: UG.mono(size: 12, color: UG.diffDel, weight: FontWeight.w500)),
                      const Spacer(),
                      InkWell(
                        onTap: widget.onOpenFiles,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: UG.surface2,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: UG.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.description_outlined, size: 13, color: UG.textPrimary),
                              const SizedBox(width: 5),
                              Text('Review', style: UG.sans(size: 12, color: UG.textPrimary, weight: FontWeight.w500)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              if (runningCount > 0) ...[
                const SizedBox(height: 10),
                Text(
                  '$runningCount task running',
                  style: UG.sans(size: 12.8, color: UG.textSecondary),
                ),
              ],

              // Minimal action row (Copy · Timestamp)
              if (!msg.streaming) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    InkWell(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: msg.content));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Copied response')),
                        );
                      },
                      borderRadius: BorderRadius.circular(6),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.copy_rounded, size: 15, color: UG.textMuted),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _relativeTime(msg.timestamp),
                      style: UG.sans(size: 12, color: UG.textMuted),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  /// Signature Antigravity floating rounded dark composer pill.
  Widget _buildFloatingComposer(AppController c) {
    final live = c.phase == RuntimePhase.live;
    final busy = c.isGenerating;
    final modelShort = c.settings.activePreset.name;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Container(
        decoration: BoxDecoration(
          color: UG.composerBg,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: UG.border, width: 1),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 10, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _promptCtrl,
              minLines: 1,
              maxLines: 5,
              style: UG.sans(size: 14.8, color: UG.textPrimary),
              textInputAction: TextInputAction.newline,
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.only(bottom: 10),
                hintText: live
                    ? 'Ask anything, @ to mention, / for actions'
                    : 'Tap the button to wake Kaggle T4 × 2…',
                hintStyle: UG.sans(size: 14.8, color: UG.textMuted),
              ),
            ),
            Row(
              children: [
                // + Quick Actions
                InkWell(
                  onTap: _openQuickActions,
                  borderRadius: BorderRadius.circular(18),
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(Icons.add_rounded, size: 21, color: UG.textSecondary),
                  ),
                ),
                const SizedBox(width: 2),
                // Sparkle + Model Picker Dropdown
                Flexible(
                  child: InkWell(
                    onTap: _openModelPicker,
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.auto_awesome_rounded, size: 14, color: UG.accent),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              modelShort,
                              overflow: TextOverflow.ellipsis,
                              style: UG.sans(size: 12.8, color: UG.textSecondary, weight: FontWeight.w500),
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
                // Shield / Auto-Stop toggle
                InkWell(
                  onTap: () {
                    final next = !c.settings.autoStopOnLeave;
                    c.saveSettings(c.settings.copyWith(autoStopOnLeave: next));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(next ? 'Auto-Stop ON (${c.settings.idleStopSec}s idle)' : 'Auto-Stop OFF')),
                    );
                  },
                  borderRadius: BorderRadius.circular(18),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(
                      c.settings.autoStopOnLeave ? Icons.verified_user_outlined : Icons.gpp_maybe_outlined,
                      size: 18.5,
                      color: c.settings.autoStopOnLeave ? UG.textSecondary : UG.warn,
                    ),
                  ),
                ),
                // Console shortcut
                InkWell(
                  onTap: widget.onOpenConsole,
                  borderRadius: BorderRadius.circular(18),
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(Icons.terminal_rounded, size: 19, color: UG.textSecondary),
                  ),
                ),
                const SizedBox(width: 6),
                // Signature White Circular Action Button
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
                      color: busy ? Colors.white : const Color(0xFF090A0D),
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
