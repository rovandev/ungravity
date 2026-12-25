import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/app_controller.dart';
import '../theme/ungravity_theme.dart';
import '../widgets/brand_mark.dart';
import '../widgets/code_block.dart';
import '../widgets/tool_card.dart';

class AgentTab extends StatefulWidget {
  final AppController controller;
  final VoidCallback onOpenSettings;

  const AgentTab({super.key, required this.controller, required this.onOpenSettings});

  @override
  State<AgentTab> createState() => _AgentTabState();
}

class _AgentTabState extends State<AgentTab> {
  final _promptCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  static const _quickPrompts = [
    ('/files', 'List workspace files and summarize the project structure.'),
    ('/plan', 'Create a step-by-step implementation plan before editing files.'),
    ('/test', 'Run the project tests or check syntax and fix any errors.'),
    ('/fix', 'Inspect the latest error, patch the root cause, and verify.'),
  ];

  @override
  void dispose() {
    _promptCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _send([String? overrideText]) {
    final text = overrideText ?? _promptCtrl.text.trim();
    if (text.isEmpty) return;
    if (overrideText == null) _promptCtrl.clear();
    widget.controller.sendPrompt(text);
    Future.delayed(const Duration(milliseconds: 120), () {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent + 240,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;

    if (c.phase == RuntimePhase.offline || c.phase == RuntimePhase.error) {
      return _buildOfflineHero(c);
    }
    if (c.phase.isBusy) {
      return _buildBootTimeline(c);
    }

    return Column(
      children: [
        Expanded(
          child: c.messages.isEmpty ? _buildEmptyLive(c) : _buildMessages(c),
        ),
        _buildComposer(c),
      ],
    );
  }

  Widget _buildOfflineHero(AppController c) {
    final preset = c.settings.activePreset;
    final hasErr = c.phase == RuntimePhase.error && c.errorMessage != null;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SurfaceCard(
            color: UG.surface1,
            padding: const EdgeInsets.all(20),
            radius: 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const BrandLogo(size: 42),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(preset.name, style: UG.display(size: 18)),
                          Text(preset.subtitle, style: UG.sans(size: 12.5, color: UG.textSecondary)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    const MetaChip(text: 'T4 × 2 · 32GB VRAM', icon: Icons.memory_rounded, color: UG.accent),
                    MetaChip(
                      text: '${(c.settings.ctxLen ~/ 1024)}K ctx',
                      icon: Icons.data_array_rounded,
                    ),
                    MetaChip(
                      text: c.cacheDatasetReady ? 'Dataset Cached' : 'HF Download',
                      icon: c.cacheDatasetReady ? Icons.bolt_rounded : Icons.cloud_download_outlined,
                      color: c.cacheDatasetReady ? UG.live : UG.warn,
                    ),
                    MetaChip(
                      text: 'Auto-stop ${c.settings.idleStopSec}s',
                      icon: Icons.timer_outlined,
                    ),
                  ],
                ),
                if (hasErr) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: UG.dangerSoft,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: UG.danger.withValues(alpha: 0.35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.error_outline_rounded, size: 16, color: UG.danger),
                            const SizedBox(width: 6),
                            Text('Launch Failed', style: UG.sans(size: 12.5, weight: FontWeight.w600, color: UG.danger)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        SelectableText(
                          c.errorMessage!,
                          style: UG.mono(size: 11, color: const Color(0xFFFDA4AF), height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton.icon(
                    onPressed: c.wakeAgent,
                    icon: const Icon(Icons.rocket_launch_rounded, size: 19),
                    label: Text(
                      hasErr ? 'Retry Wake GPU' : 'Wake UnGravity GPU',
                      style: UG.sans(size: 14.5, weight: FontWeight.w600, color: const Color(0xFF04131E)),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: UG.accent,
                      foregroundColor: const Color(0xFF04131E),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                if (!c.cacheDatasetReady) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: OutlinedButton.icon(
                      onPressed: c.cacheBuilding ? null : c.buildModelCacheDataset,
                      icon: c.cacheBuilding
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2, color: UG.accent),
                            )
                          : const Icon(Icons.download_for_offline_outlined, size: 17),
                      label: Text(
                        c.cacheBuilding
                            ? (c.cacheStatusText.isEmpty ? 'Caching on CPU...' : c.cacheStatusText)
                            : 'Pre-cache Model on CPU (0 GPU quota)',
                        overflow: TextOverflow.ellipsis,
                        style: UG.sans(size: 12.5, weight: FontWeight.w500, color: UG.textPrimary),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: UG.border),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: SurfaceCard(
                  onTap: () => c.saveSettings(c.settings.copyWith(autoWakeOnOpen: !c.settings.autoWakeOnOpen)),
                  padding: const EdgeInsets.all(13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.play_circle_outline_rounded,
                            size: 17,
                            color: c.settings.autoWakeOnOpen ? UG.accent : UG.textMuted,
                          ),
                          const Spacer(),
                          Text(
                            c.settings.autoWakeOnOpen ? 'ON' : 'OFF',
                            style: UG.mono(
                              size: 10.5,
                              color: c.settings.autoWakeOnOpen ? UG.accent : UG.textMuted,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text('Auto-Wake', style: UG.sans(size: 13, weight: FontWeight.w600)),
                      Text('Start on app open', style: UG.sans(size: 11.5, color: UG.textSecondary)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SurfaceCard(
                  onTap: () => c.saveSettings(c.settings.copyWith(autoStopOnLeave: !c.settings.autoStopOnLeave)),
                  padding: const EdgeInsets.all(13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.power_settings_new_rounded,
                            size: 17,
                            color: c.settings.autoStopOnLeave ? UG.live : UG.textMuted,
                          ),
                          const Spacer(),
                          Text(
                            c.settings.autoStopOnLeave ? 'ON' : 'OFF',
                            style: UG.mono(
                              size: 10.5,
                              color: c.settings.autoStopOnLeave ? UG.live : UG.textMuted,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text('Auto-Stop', style: UG.sans(size: 13, weight: FontWeight.w600)),
                      Text('Stop when I leave', style: UG.sans(size: 11.5, color: UG.textSecondary)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SurfaceCard(
            onTap: widget.onOpenSettings,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                const Icon(Icons.tune_rounded, size: 18, color: UG.textSecondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Switch model, context window, or connect manually',
                    style: UG.sans(size: 12.8, color: UG.textSecondary),
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, size: 18, color: UG.textMuted),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBootTimeline(AppController c) {
    final stage = c.phase.stageIndex;
    final steps = [
      ('Push Worker Kernel', '${c.credentials?.username ?? "kaggle"}/${c.settings.kernelSlug}'),
      ('Allocate GPU T4 × 2', '2 × 16 GB VRAM · private runtime'),
      ('Load ${c.settings.activePreset.name}', c.cacheDatasetReady ? 'Reading /kaggle/input cache' : 'Downloading via hf_transfer'),
      ('Secure Tunnel Handshake', 'Encrypted URL & agent runtime'),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SurfaceCard(
            padding: const EdgeInsets.all(18),
            radius: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    StatusDot(phase: c.phase, size: 10),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(c.phase.label, style: UG.display(size: 18)),
                    ),
                    MetaChip(
                      text: '${c.bootElapsedSec}s',
                      icon: Icons.timer_outlined,
                      color: UG.warn,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(c.statusMessage, style: UG.sans(size: 12.8, color: UG.textSecondary)),
                const SizedBox(height: 18),
                for (int i = 0; i < steps.length; i++) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: i < stage
                            ? const Icon(Icons.check_circle_rounded, size: 19, color: UG.live)
                            : i == stage
                                ? const Padding(
                                    padding: EdgeInsets.all(2),
                                    child: CircularProgressIndicator(strokeWidth: 2, color: UG.accent),
                                  )
                                : const Icon(Icons.radio_button_unchecked_rounded, size: 18, color: UG.textMuted),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              steps[i].$1,
                              style: UG.sans(
                                size: 13.5,
                                weight: i == stage ? FontWeight.w600 : FontWeight.w500,
                                color: i <= stage ? UG.textPrimary : UG.textMuted,
                              ),
                            ),
                            Text(
                              steps[i].$2,
                              style: UG.mono(size: 11, color: UG.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (i < steps.length - 1) const SizedBox(height: 12),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF0C1016),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: UG.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('LIVE BOOT LOG', style: UG.mono(size: 10.5, color: UG.textMuted, weight: FontWeight.w600)),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 200),
                  child: SingleChildScrollView(
                    reverse: true,
                    child: Text(
                      c.bootLogs.isEmpty ? 'Waiting for events...' : c.bootLogs.join('\n'),
                      style: UG.mono(size: 11, color: const Color(0xFF94A3B8), height: 1.45),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: c.stopAgent,
            icon: const Icon(Icons.close_rounded, size: 16, color: UG.textSecondary),
            label: Text('Cancel', style: UG.sans(size: 13, color: UG.textSecondary)),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyLive(AppController c) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const BrandLogo(size: 54),
            const SizedBox(height: 14),
            Text('Agent Ready', style: UG.display(size: 21)),
            const SizedBox(height: 6),
            Text(
              'Running ${c.settings.activePreset.name} inside /kaggle/working/project.\nAsk me to build, edit, run commands, or debug.',
              textAlign: TextAlign.center,
              style: UG.sans(size: 13, color: UG.textSecondary, height: 1.45),
            ),
            const SizedBox(height: 22),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                _starterCard('Build a FastAPI app', 'Create a clean FastAPI todo API with tests and run pytest.'),
                _starterCard('Inspect workspace', 'List files in /kaggle/working/project and check Python/Node versions.'),
                _starterCard('Write a scraper', 'Write a Python script with error handling and test it in bash.'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _starterCard(String title, String prompt) {
    return SurfaceCard(
      onTap: () => _send(prompt),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      color: UG.surface1,
      radius: 10,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.arrow_outward_rounded, size: 14, color: UG.accent),
          const SizedBox(width: 6),
          Text(title, style: UG.sans(size: 12.5, weight: FontWeight.w500)),
        ],
      ),
    );
  }

  Widget _buildMessages(AppController c) {
    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
      itemCount: c.messages.length,
      itemBuilder: (_, i) {
        final msg = c.messages[i];
        if (msg.role == MessageRole.user) {
          return Align(
            alignment: Alignment.centerRight,
            child: Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.84),
              margin: const EdgeInsets.only(bottom: 14, top: 4),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: UG.surface3,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(14),
                  topRight: Radius.circular(14),
                  bottomLeft: Radius.circular(14),
                  bottomRight: Radius.circular(4),
                ),
                border: Border.all(color: UG.border),
              ),
              child: SelectableText(msg.content, style: UG.sans(size: 14, height: 1.45)),
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const BrandLogo(size: 20, rounded: true),
                  const SizedBox(width: 7),
                  Text('UnGravity', style: UG.sans(size: 12, weight: FontWeight.w600, color: UG.textSecondary)),
                  if (msg.streaming) ...[
                    const SizedBox(width: 8),
                    const SizedBox(
                      width: 11,
                      height: 11,
                      child: CircularProgressIndicator(strokeWidth: 1.6, color: UG.accent),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              if (msg.tools.isNotEmpty) ...[
                for (final t in msg.tools) ToolExecutionCard(tool: t),
                const SizedBox(height: 6),
              ],
              if (msg.content.isNotEmpty)
                RichAgentText(text: msg.content, streaming: msg.streaming)
              else if (msg.streaming && msg.tools.isEmpty)
                Text('Thinking...', style: UG.mono(size: 12, color: UG.textMuted)),
              if (msg.error != null) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: UG.dangerSoft,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: UG.danger.withValues(alpha: 0.3)),
                  ),
                  child: Text(msg.error!, style: UG.mono(size: 11.5, color: const Color(0xFFFDA4AF))),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildComposer(AppController c) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: const BoxDecoration(
        color: UG.surface1,
        border: Border(top: BorderSide(color: UG.borderSubtle, width: 1)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                for (final qp in _quickPrompts)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: InkWell(
                      onTap: () {
                        _promptCtrl.text = qp.$2;
                        _promptCtrl.selection = TextSelection.fromPosition(
                          TextPosition(offset: _promptCtrl.text.length),
                        );
                      },
                      borderRadius: BorderRadius.circular(7),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: UG.surface2,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: UG.border),
                        ),
                        child: Text(qp.$1, style: UG.mono(size: 11, color: UG.accent)),
                      ),
                    ),
                  ),
                if (c.messages.isNotEmpty)
                  InkWell(
                    onTap: c.clearChat,
                    borderRadius: BorderRadius.circular(7),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: UG.surface2,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: UG.border),
                      ),
                      child: Text('Clear', style: UG.mono(size: 11, color: UG.textMuted)),
                    ),
                  ),
              ],
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _promptCtrl,
                  minLines: 1,
                  maxLines: 5,
                  style: UG.sans(size: 14),
                  textInputAction: TextInputAction.newline,
                  decoration: InputDecoration(
                    hintText: 'Ask UnGravity to code, edit, or run commands...',
                    fillColor: UG.surface2,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: UG.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: UG.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: UG.accent, width: 1.2),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 44,
                height: 44,
                child: FilledButton(
                  onPressed: c.isGenerating ? c.stopGeneration : _send,
                  style: FilledButton.styleFrom(
                    padding: EdgeInsets.zero,
                    backgroundColor: c.isGenerating ? UG.danger : UG.accent,
                    foregroundColor: c.isGenerating ? Colors.white : const Color(0xFF04131E),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                  child: Icon(
                    c.isGenerating ? Icons.stop_rounded : Icons.arrow_upward_rounded,
                    size: 21,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
