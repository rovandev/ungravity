import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/app_controller.dart';
import '../theme/ungravity_theme.dart';
import '../widgets/brand_mark.dart';

class ConsoleTab extends StatefulWidget {
  final AppController controller;

  const ConsoleTab({super.key, required this.controller});

  @override
  State<ConsoleTab> createState() => _ConsoleTabState();
}

class _ConsoleTabState extends State<ConsoleTab> {
  final _cmdCtrl = TextEditingController();
  bool _showTelemetry = false;

  @override
  void dispose() {
    _cmdCtrl.dispose();
    super.dispose();
  }

  void _run() {
    final cmd = _cmdCtrl.text.trim();
    if (cmd.isEmpty) return;
    _cmdCtrl.clear();
    widget.controller.runShell(cmd);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;

    return ColoredBox(
      color: UG.bg,
      child: Column(
        children: [
          Container(
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: UG.borderSubtle)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _underlineTab('Shell', !_showTelemetry, () => setState(() => _showTelemetry = false)),
                const SizedBox(width: 24),
                _underlineTab('Telemetry', _showTelemetry, () => setState(() => _showTelemetry = true)),
                const Spacer(),
                if (!_showTelemetry && c.terminalHistory.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.delete_sweep_outlined, size: 18, color: UG.textMuted),
                    tooltip: 'Clear output',
                    visualDensity: VisualDensity.compact,
                    onPressed: c.clearTerminal,
                  ),
                if (_showTelemetry)
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, size: 18, color: UG.textMuted),
                    tooltip: 'Refresh quota',
                    visualDensity: VisualDensity.compact,
                    onPressed: c.refreshAccountMeta,
                  ),
              ],
            ),
          ),
          Expanded(
            child: _showTelemetry ? _buildTelemetry(c) : _buildShell(c),
          ),
        ],
      ),
    );
  }

  Widget _underlineTab(String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: active ? UG.whiteBtn : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Text(
          label,
          style: UG.sans(
            size: 13.5,
            weight: active ? FontWeight.w600 : FontWeight.w400,
            color: active ? UG.textPrimary : UG.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _buildShell(AppController c) {
    if (c.phase != RuntimePhase.live) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.terminal_rounded, size: 28, color: UG.textMuted),
              const SizedBox(height: 12),
              Text('Shell offline', style: UG.sans(size: 15.5, weight: FontWeight.w600)),
              const SizedBox(height: 5),
              Text(
                'Available once Kaggle GPU T4 × 2 is live.',
                textAlign: TextAlign.center,
                style: UG.sans(size: 13.2, color: UG.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    return ColoredBox(
      color: UG.bgPure,
      child: Column(
        children: [
          Expanded(
            child: c.terminalHistory.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '/kaggle/working/project',
                            style: UG.mono(size: 12, color: UG.textMuted),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: ['ls -la', 'nvidia-smi', 'python3 --version']
                                .map(
                                  (cmd) => InkWell(
                                    onTap: () => c.runShell(cmd),
                                    borderRadius: BorderRadius.circular(18),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                      decoration: BoxDecoration(
                                        color: UG.surface1,
                                        borderRadius: BorderRadius.circular(18),
                                        border: Border.all(color: UG.border),
                                      ),
                                      child: Text(cmd, style: UG.mono(size: 11.5, color: UG.textSecondary)),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    itemCount: c.terminalHistory.length,
                    separatorBuilder: (_, _) => const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Divider(height: 1, color: UG.borderSubtle),
                    ),
                    itemBuilder: (_, i) {
                      final e = c.terminalHistory[i];
                      final ok = e.exitCode == 0;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: SelectableText(
                                  '\$ ${e.command}',
                                  style: UG.mono(size: 12.2, color: UG.inlineCodeText, weight: FontWeight.w500),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                ok ? '0' : 'exit ${e.exitCode}',
                                style: UG.mono(size: 11, color: ok ? UG.diffAdd : UG.diffDel),
                              ),
                            ],
                          ),
                          if (e.output.trim().isNotEmpty) ...[
                            const SizedBox(height: 6),
                            SelectableText(
                              e.output.trimRight(),
                              style: UG.mono(size: 11.5, color: const Color(0xFFD1D5DB), height: 1.45),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
          ),
          // Floating rounded command capsule matching AgentTab composer pill
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Container(
              decoration: BoxDecoration(
                color: UG.composerBg,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: UG.border),
              ),
              padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
              child: Row(
                children: [
                  Text('\$ ', style: UG.mono(size: 13.5, color: UG.textMuted, weight: FontWeight.w600)),
                  Expanded(
                    child: TextField(
                      controller: _cmdCtrl,
                      onSubmitted: (_) => _run(),
                      autocorrect: false,
                      style: UG.mono(size: 13, color: UG.textPrimary),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: 'Run command...',
                        hintStyle: UG.mono(size: 13, color: UG.textMuted),
                        contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: c.terminalRunning ? null : _run,
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: const BoxDecoration(
                        color: UG.whiteBtn,
                        shape: BoxShape.circle,
                      ),
                      child: c.terminalRunning
                          ? const Center(
                              child: SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF090A0D)),
                              ),
                            )
                          : const Icon(Icons.arrow_upward_rounded, size: 18, color: Color(0xFF090A0D)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTelemetry(AppController c) {
    final t = c.telemetry;
    final q = c.quota;

    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 10, 0, 32),
      children: [
        if (q != null) ...[
          _sectionHeader('WEEKLY GPU QUOTA'),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      '${q.gpuRemaining.toStringAsFixed(1)}h',
                      style: UG.display(size: 28, color: UG.textPrimary),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'remaining of ${q.gpuTotalHours.toStringAsFixed(0)}h',
                      style: UG.sans(size: 13, color: UG.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: q.gpuTotalHours > 0 ? (q.gpuUsedHours / q.gpuTotalHours).clamp(0.0, 1.0) : 0,
                    minHeight: 3,
                    backgroundColor: UG.borderSubtle,
                    color: q.gpuRemaining < 3 ? UG.danger : UG.accent,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: UG.borderSubtle),
        ],
        const SizedBox(height: 10),
        _sectionHeader('RUNTIME'),
        if (t == null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Text(
              'Start the GPU runtime to inspect Dual-T4 VRAM, temperature, engine, and idle watchdog status.',
              style: UG.sans(size: 13.5, color: UG.textSecondary),
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Row(
              children: [
                StatusDot(phase: c.phase, size: 8),
                const SizedBox(width: 10),
                Text(c.phase.label, style: UG.sans(size: 14.5, weight: FontWeight.w500)),
                const Spacer(),
                Text(
                  t.busyCount > 0 ? 'BUSY (${t.busyCount})' : 'IDLE',
                  style: UG.mono(
                    size: 11,
                    color: t.busyCount > 0 ? UG.warn : UG.live,
                    weight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          _kv('Model', t.model),
          _kv('Engine', t.engine),
          _kv('Context', '${t.ctxLen ~/ 1024}K tokens'),
          _kv('Weight source', t.cached ? 'Dataset cache' : 'HF download'),
          _kv('Uptime', '${t.uptimeSec ~/ 60}m ${t.uptimeSec % 60}s'),
          _kv('Watchdog', '${t.idleSec}s / ${t.idleStopSec}s idle'),
          if (t.gpus.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Divider(height: 1, color: UG.borderSubtle),
            const SizedBox(height: 10),
            _sectionHeader('GPUS'),
            for (final g in t.gpus) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('GPU ${g.index} · ${g.name}', style: UG.sans(size: 14, weight: FontWeight.w500)),
                        const Spacer(),
                        Text('${g.tempC}°C', style: UG.mono(size: 11.5, color: UG.textMuted)),
                      ],
                    ),
                    const SizedBox(height: 9),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: g.memTotalMb > 0 ? (g.memUsedMb / g.memTotalMb).clamp(0.0, 1.0) : 0,
                        minHeight: 3,
                        backgroundColor: UG.borderSubtle,
                        color: UG.accent,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${(g.memUsedMb / 1024).toStringAsFixed(1)} / ${(g.memTotalMb / 1024).toStringAsFixed(1)} GB VRAM',
                          style: UG.mono(size: 11.2, color: UG.textSecondary),
                        ),
                        Text(
                          '${g.utilPct}% util',
                          style: UG.mono(size: 11.2, color: UG.live),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, indent: 18, endIndent: 18, color: UG.borderSubtle),
            ],
          ],
        ],
      ],
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 4),
      child: Text(
        title,
        style: UG.mono(size: 10.5, color: UG.textMuted, weight: FontWeight.w600),
      ),
    );
  }

  Widget _kv(String k, String v) {
    return Column(
      children: [
        const Divider(height: 1, indent: 18, endIndent: 18, color: UG.borderSubtle),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          child: Row(
            children: [
              SizedBox(
                width: 118,
                child: Text(k, style: UG.sans(size: 13, color: UG.textMuted)),
              ),
              Expanded(
                child: Text(
                  v,
                  textAlign: TextAlign.right,
                  style: UG.mono(size: 12, color: UG.textPrimary),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
