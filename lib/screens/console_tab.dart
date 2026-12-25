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

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: UG.surface1,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: UG.border),
            ),
            child: Row(
              children: [
                _tabBtn('Shell', !_showTelemetry, () => setState(() => _showTelemetry = false)),
                _tabBtn('GPU Telemetry', _showTelemetry, () => setState(() => _showTelemetry = true)),
              ],
            ),
          ),
        ),
        Expanded(
          child: _showTelemetry ? _buildTelemetry(c) : _buildShell(c),
        ),
      ],
    );
  }

  Widget _tabBtn(String label, bool active, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? UG.surface3 : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: UG.sans(
              size: 12.8,
              weight: active ? FontWeight.w600 : FontWeight.w500,
              color: active ? UG.textPrimary : UG.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildShell(AppController c) {
    if (c.phase != RuntimePhase.live) {
      return Center(
        child: Text(
          'Shell available once GPU T4 × 2 is live.',
          style: UG.sans(size: 13.5, color: UG.textSecondary),
        ),
      );
    }

    return Column(
      children: [
        Expanded(
          child: c.terminalHistory.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.terminal_rounded, size: 32, color: UG.textMuted),
                      const SizedBox(height: 8),
                      Text('cwd: /kaggle/working/project', style: UG.mono(size: 12, color: UG.textMuted)),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        children: ['ls -la', 'nvidia-smi', 'python3 --version']
                            .map((cmd) => ActionChip(
                                  label: Text(cmd, style: UG.mono(size: 11, color: UG.accent)),
                                  backgroundColor: UG.surface2,
                                  side: const BorderSide(color: UG.border),
                                  onPressed: () => c.runShell(cmd),
                                ))
                            .toList(),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                  itemCount: c.terminalHistory.length,
                  itemBuilder: (_, i) {
                    final e = c.terminalHistory[i];
                    final ok = e.exitCode == 0;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0C1016),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: UG.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: SelectableText(
                                  '\$ ${e.command}',
                                  style: UG.mono(size: 12, color: UG.accent, weight: FontWeight.w600),
                                ),
                              ),
                              MetaChip(
                                text: 'exit ${e.exitCode}',
                                color: ok ? UG.live : UG.danger,
                              ),
                            ],
                          ),
                          if (e.output.trim().isNotEmpty) ...[
                            const SizedBox(height: 8),
                            SelectableText(
                              e.output.trimRight(),
                              style: UG.mono(size: 11.5, color: const Color(0xFFCBD5E1), height: 1.4),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          decoration: const BoxDecoration(
            color: UG.surface1,
            border: Border(top: BorderSide(color: UG.borderSubtle)),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _cmdCtrl,
                  onSubmitted: (_) => _run(),
                  autocorrect: false,
                  style: UG.mono(size: 13),
                  decoration: InputDecoration(
                    hintText: 'Enter bash command...',
                    prefixText: '\$ ',
                    prefixStyle: UG.mono(size: 13, color: UG.accent, weight: FontWeight.w600),
                    fillColor: UG.surface2,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 44,
                height: 44,
                child: FilledButton(
                  onPressed: c.terminalRunning ? null : _run,
                  style: FilledButton.styleFrom(
                    padding: EdgeInsets.zero,
                    backgroundColor: UG.accent,
                    foregroundColor: const Color(0xFF04131E),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: c.terminalRunning
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF04131E)),
                        )
                      : const Icon(Icons.play_arrow_rounded, size: 22),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTelemetry(AppController c) {
    final t = c.telemetry;
    final q = c.quota;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
      children: [
        if (q != null)
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('WEEKLY KAGGLE GPU QUOTA', style: UG.mono(size: 10.5, color: UG.textMuted, weight: FontWeight.w600)),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${q.gpuRemaining.toStringAsFixed(1)}h',
                      style: UG.display(size: 26, color: UG.live),
                    ),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        'of ${q.gpuTotalHours.toStringAsFixed(0)}h remaining',
                        style: UG.sans(size: 13, color: UG.textSecondary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: q.gpuTotalHours > 0 ? (q.gpuUsedHours / q.gpuTotalHours).clamp(0.0, 1.0) : 0,
                    minHeight: 7,
                    backgroundColor: UG.surface3,
                    color: q.gpuRemaining < 3 ? UG.danger : UG.accent,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        if (t == null)
          SurfaceCard(
            child: Text(
              'Start the GPU agent to see live Dual-T4 VRAM, temperature, and watchdog countdown.',
              style: UG.sans(size: 13, color: UG.textSecondary),
            ),
          )
        else ...[
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    StatusDot(phase: c.phase, size: 9),
                    const SizedBox(width: 8),
                    Text('Runtime Status', style: UG.sans(size: 14, weight: FontWeight.w600)),
                    const Spacer(),
                    MetaChip(
                      text: t.busyCount > 0 ? 'BUSY (${t.busyCount})' : 'IDLE',
                      color: t.busyCount > 0 ? UG.warn : UG.live,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _kv('Model', t.model),
                _kv('Engine', t.engine),
                _kv('Context Window', '${t.ctxLen} tokens'),
                _kv('Weight Source', t.cached ? 'Private Dataset Cache (/kaggle/input)' : 'Hugging Face Download'),
                _kv('Uptime', '${t.uptimeSec ~/ 60}m ${t.uptimeSec % 60}s'),
                _kv('Watchdog Auto-Stop', 'Stops after ${t.idleStopSec}s idle (current: ${t.idleSec}s)'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (final g in t.gpus) ...[
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.memory_rounded, size: 17, color: UG.accent),
                      const SizedBox(width: 7),
                      Text('GPU ${g.index} · ${g.name}', style: UG.sans(size: 13.5, weight: FontWeight.w600)),
                      const Spacer(),
                      Text('${g.tempC}°C', style: UG.mono(size: 11.5, color: UG.textSecondary)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: LinearProgressIndicator(
                      value: g.memTotalMb > 0 ? (g.memUsedMb / g.memTotalMb).clamp(0.0, 1.0) : 0,
                      minHeight: 8,
                      backgroundColor: UG.surface3,
                      color: UG.accent,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${(g.memUsedMb / 1024).toStringAsFixed(1)} / ${(g.memTotalMb / 1024).toStringAsFixed(1)} GB VRAM',
                        style: UG.mono(size: 11.5, color: UG.textSecondary),
                      ),
                      Text(
                        '${g.utilPct}% util',
                        style: UG.mono(size: 11.5, color: UG.live),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ],
    );
  }

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 128,
            child: Text(k, style: UG.sans(size: 12.2, color: UG.textMuted)),
          ),
          Expanded(
            child: Text(v, style: UG.mono(size: 11.8, color: UG.textPrimary)),
          ),
        ],
      ),
    );
  }
}
