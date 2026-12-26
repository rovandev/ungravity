import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/app_controller.dart';
import '../theme/ungravity_theme.dart';

class SettingsTab extends StatefulWidget {
  final AppController controller;

  const SettingsTab({super.key, required this.controller});

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  Future<void> _openSheet({
    required String title,
    required WidgetBuilder builder,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: UG.surface1,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: UG.border),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(top: 10, bottom: 14),
                  decoration: BoxDecoration(
                    color: UG.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Text(title, style: UG.sans(size: 16, weight: FontWeight.w600)),
              ),
              const Divider(height: 1, color: UG.borderSubtle),
              Flexible(child: SingleChildScrollView(child: builder(ctx))),
            ],
          ),
        ),
      ),
    );
  }

  void _openModelSheet() {
    final c = widget.controller;
    final repoCtrl = TextEditingController(text: c.settings.customRepoId);
    final fileCtrl = TextEditingController(text: c.settings.customFilename);

    _openSheet(
      title: 'Model preset',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final s = c.settings;
          return Padding(
            padding: const EdgeInsets.fromLTRB(0, 4, 0, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int i = 0; i < ModelPreset.defaults.length; i++) ...[
                  Builder(builder: (_) {
                    final p = ModelPreset.defaults[i];
                    final selected = s.modelPresetId == p.id;
                    return InkWell(
                      onTap: () {
                        c.saveSettings(s.copyWith(modelPresetId: p.id));
                        setSheetState(() {});
                        if (p.id != 'custom') Navigator.pop(ctx);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          p.name,
                                          style: UG.sans(size: 14.5, weight: FontWeight.w500),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        p.sizeLabel,
                                        style: UG.mono(size: 11, color: UG.textMuted),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    p.subtitle,
                                    style: UG.sans(size: 12.5, color: UG.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Icon(
                              selected ? Icons.check_rounded : Icons.circle_outlined,
                              size: selected ? 20 : 18,
                              color: selected ? UG.whiteBtn : UG.textMuted,
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  if (i < ModelPreset.defaults.length - 1)
                    const Divider(height: 1, indent: 20, endIndent: 20, color: UG.borderSubtle),
                ],
                if (c.settings.modelPresetId == 'custom') ...[
                  const Divider(height: 1, color: UG.borderSubtle),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: repoCtrl,
                          style: UG.mono(size: 12.5),
                          decoration: const InputDecoration(
                            labelText: 'Hugging Face Repo ID',
                            hintText: 'owner/model-GGUF',
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: fileCtrl,
                          style: UG.mono(size: 12.5),
                          decoration: const InputDecoration(
                            labelText: 'GGUF Filename',
                            hintText: 'model.Q4_K_M.gguf',
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton(
                          onPressed: () {
                            c.saveSettings(c.settings.copyWith(
                              customRepoId: repoCtrl.text.trim(),
                              customFilename: fileCtrl.text.trim(),
                            ));
                            Navigator.pop(ctx);
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: UG.whiteBtn,
                            foregroundColor: const Color(0xFF090A0D),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                          ),
                          child: Text('Save custom model', style: UG.sans(size: 14, color: const Color(0xFF090A0D), weight: FontWeight.w600)),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    ).whenComplete(() {
      repoCtrl.dispose();
      fileCtrl.dispose();
    });
  }

  void _openChoiceSheet<T>({
    required String title,
    required List<(T value, String label, String? subtitle)> items,
    required T current,
    required ValueChanged<T> onSelect,
  }) {
    _openSheet(
      title: title,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int i = 0; i < items.length; i++) ...[
              InkWell(
                onTap: () {
                  onSelect(items[i].$1);
                  Navigator.pop(ctx);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(items[i].$2, style: UG.sans(size: 14.5, weight: FontWeight.w500)),
                            if (items[i].$3 != null) ...[
                              const SizedBox(height: 2),
                              Text(items[i].$3!, style: UG.sans(size: 12.2, color: UG.textSecondary)),
                            ],
                          ],
                        ),
                      ),
                      if (items[i].$1 == current)
                        const Icon(Icons.check_rounded, size: 19, color: UG.whiteBtn),
                    ],
                  ),
                ),
              ),
              if (i < items.length - 1)
                const Divider(height: 1, indent: 20, endIndent: 20, color: UG.borderSubtle),
            ],
          ],
        ),
      ),
    );
  }

  void _openSystemPromptSheet() {
    final c = widget.controller;
    final ctrl = TextEditingController(text: c.settings.systemPrompt);
    _openSheet(
      title: 'System prompt',
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: ctrl,
              minLines: 4,
              maxLines: 8,
              style: UG.sans(size: 13.5, height: 1.5),
              decoration: const InputDecoration(hintText: 'Agent instructions...'),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () {
                final text = ctrl.text.trim();
                if (text.isNotEmpty) {
                  c.saveSettings(c.settings.copyWith(systemPrompt: text));
                }
                Navigator.pop(ctx);
              },
              style: FilledButton.styleFrom(
                backgroundColor: UG.whiteBtn,
                foregroundColor: const Color(0xFF090A0D),
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              ),
              child: Text('Save prompt', style: UG.sans(size: 14, color: const Color(0xFF090A0D), weight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    ).whenComplete(ctrl.dispose);
  }

  void _openManualEndpointSheet() {
    final c = widget.controller;
    final urlCtrl = TextEditingController(text: c.settings.manualTunnelUrl);
    final tokCtrl = TextEditingController(text: c.settings.manualSessionToken);

    _openSheet(
      title: 'Manual tunnel override',
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Connect directly to a running Cloudflare tunnel URL and session token.',
              style: UG.sans(size: 12.8, color: UG.textSecondary),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: urlCtrl,
              style: UG.mono(size: 12.5),
              decoration: const InputDecoration(
                labelText: 'Tunnel URL',
                hintText: 'https://xxxx.trycloudflare.com',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: tokCtrl,
              style: UG.mono(size: 12.5),
              decoration: const InputDecoration(
                labelText: 'Session Bearer Token',
                hintText: 'ug_...',
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                if (c.settings.manualTunnelUrl.isNotEmpty) ...[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        await c.saveSettings(c.settings.copyWith(
                          manualTunnelUrl: '',
                          manualSessionToken: '',
                        ));
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: UG.border),
                        foregroundColor: UG.textSecondary,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                      ),
                      child: const Text('Clear'),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: () async {
                      final url = urlCtrl.text.trim();
                      final tok = tokCtrl.text.trim();
                      await c.saveSettings(c.settings.copyWith(
                        manualTunnelUrl: url,
                        manualSessionToken: tok,
                      ));
                      final ok = await c.connectManual(url, tok);
                      if (!mounted) return;
                      if (ctx.mounted) Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(ok ? 'Connected to manual tunnel' : 'Connection failed')),
                      );
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: UG.whiteBtn,
                      foregroundColor: const Color(0xFF090A0D),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                    ),
                    child: Text('Connect', style: UG.sans(size: 14, color: const Color(0xFF090A0D), weight: FontWeight.w600)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ).whenComplete(() {
      urlCtrl.dispose();
      tokCtrl.dispose();
    });
  }

  void _openExternalApiSheet() {
    final c = widget.controller;
    final baseCtrl = TextEditingController(text: c.settings.externalApiBaseUrl);
    final modelCtrl = TextEditingController(text: c.settings.externalApiModel);
    final keyCtrl = TextEditingController(text: c.externalApiKey);
    bool enabled = c.settings.useExternalApi;

    _openSheet(
      title: 'DeepSeek V4.1-Flash 1214 (API)',
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'DeepSeek-V4.1-Flash-1214-Uncensored is 763B (~225–510 GB), so it cannot fit inside free Kaggle T4 × 2 (32 GB VRAM). Enable this to run that exact model via any OpenAI-compatible API while keeping all 39 tools (shell, files, git, search, Playwright browser) executing inside Kaggle.',
                style: UG.sans(size: 12.6, color: UG.textSecondary, height: 1.48),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text('Use external API brain', style: UG.sans(size: 14, weight: FontWeight.w500)),
                  ),
                  Switch(
                    value: enabled,
                    onChanged: (v) => setSheetState(() => enabled = v),
                    activeThumbColor: const Color(0xFF09090B),
                    activeTrackColor: UG.whiteBtn,
                    inactiveThumbColor: UG.textMuted,
                    inactiveTrackColor: UG.surface2,
                    trackOutlineColor: WidgetStateProperty.all(UG.border),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: baseCtrl,
                style: UG.mono(size: 12.2),
                decoration: const InputDecoration(
                  labelText: 'OpenAI-compatible Base URL',
                  hintText: 'https://cloud-api.near.ai/v1',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: modelCtrl,
                style: UG.mono(size: 12.2),
                decoration: const InputDecoration(
                  labelText: 'Model ID',
                  hintText: 'deepseek-ai/DeepSeek-V4.1-Flash-1214-abliterated',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: keyCtrl,
                obscureText: true,
                style: UG.mono(size: 12.2),
                decoration: const InputDecoration(
                  labelText: 'API Key (stored encrypted on device)',
                  hintText: 'sk-...',
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () async {
                  await c.saveExternalApiKey(keyCtrl.text);
                  await c.saveSettings(c.settings.copyWith(
                    useExternalApi: enabled,
                    externalApiBaseUrl: baseCtrl.text.trim(),
                    externalApiModel: modelCtrl.text.trim(),
                  ));
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                style: FilledButton.styleFrom(
                  backgroundColor: UG.whiteBtn,
                  foregroundColor: const Color(0xFF09090B),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                ),
                child: Text(
                  'Save API settings',
                  style: UG.sans(size: 14, color: const Color(0xFF09090B), weight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    ).whenComplete(() {
      baseCtrl.dispose();
      modelCtrl.dispose();
      keyCtrl.dispose();
    });
  }

  void _showWorkerPreview() {
    final code = widget.controller.previewWorkerScript();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: UG.bgPure,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: UG.border),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.82,
        maxChildSize: 0.95,
        builder: (_, scrollCtrl) => Column(
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 10),
                decoration: BoxDecoration(
                  color: UG.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 10, 8),
              child: Row(
                children: [
                  Text('Generated worker script', style: UG.sans(size: 15.5, weight: FontWeight.w600)),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.copy_outlined, size: 18, color: UG.textSecondary),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: code));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Worker script copied')),
                      );
                    },
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: UG.borderSubtle),
            Expanded(
              child: SingleChildScrollView(
                controller: scrollCtrl,
                padding: const EdgeInsets.all(16),
                child: SelectableText(
                  code,
                  style: UG.mono(size: 11, color: const Color(0xFFCBD5E1), height: 1.45),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmUnbind() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: UG.surface1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: UG.border),
        ),
        title: Text('Unbind Kaggle account?', style: UG.sans(size: 16.5, weight: FontWeight.w600)),
        content: Text(
          'Your saved Kaggle token and active session pointers will be cleared from this device.',
          style: UG.sans(size: 13.5, color: UG.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel', style: UG.sans(size: 13.5, color: UG.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Unbind', style: UG.sans(size: 13.5, color: UG.danger, weight: FontWeight.w600)),
          ),
        ],
      ),
    );
    if (ok == true) await widget.controller.unbindKaggle();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final s = c.settings;
    final preset = s.activePreset;
    final cachePct = (c.cacheProgress * 100).round();

    return ColoredBox(
      color: UG.bg,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 36),
        children: [
          _sectionHeader('MODEL & CONTEXT'),
          _navRow(
            icon: Icons.auto_awesome_outlined,
            title: 'Active model',
            subtitle: s.useExternalApi
                ? '${s.activeModelDisplayName} (External API)'
                : '${preset.name} (Kaggle T4 × 2)',
            trailingText: s.useExternalApi ? 'API' : preset.sizeLabel,
            onTap: _openModelSheet,
          ),
          _hairline(),
          _navRow(
            icon: Icons.cloud_outlined,
            title: 'DeepSeek V4.1-Flash 1214 (API)',
            subtitle: s.useExternalApi
                ? 'Active · ${s.externalApiBaseUrl}'
                : '763B uncensored (too big for free 32GB T4×2) · Runs all 39 Kaggle tools',
            trailingText: c.externalApiKey.isNotEmpty ? 'Key set' : 'Setup',
            onTap: _openExternalApiSheet,
          ),
          _hairline(),
          _navRow(
            icon: Icons.data_array_rounded,
            title: 'Context window',
            subtitle: '${s.ctxLen ~/ 1024}K tokens',
            onTap: () => _openChoiceSheet<int>(
              title: 'Context window',
              current: s.ctxLen,
              items: const [
                (8192, '8K tokens', 'Fastest boot & lowest VRAM'),
                (16384, '16K tokens', 'Balanced for small repos'),
                (32768, '32K tokens', 'Recommended for coding agents'),
                (65536, '64K tokens', 'Long context (uses more VRAM)'),
              ],
              onSelect: (v) => c.saveSettings(s.copyWith(ctxLen: v)),
            ),
          ),
          _hairline(),
          _navRow(
            icon: Icons.tune_rounded,
            title: 'System prompt',
            subtitle: s.systemPrompt,
            subtitleMaxLines: 1,
            onTap: _openSystemPromptSheet,
          ),

          const SizedBox(height: 18),
          _sectionHeader('AUTO-LIFECYCLE'),
          _switchRow(
            icon: Icons.bolt_outlined,
            title: 'Auto-wake on open',
            subtitle: 'Start Kaggle GPU when opening UnGravity',
            value: s.autoWakeOnOpen,
            onChanged: (v) => c.saveSettings(s.copyWith(autoWakeOnOpen: v)),
          ),
          _hairline(),
          _switchRow(
            icon: Icons.bedtime_outlined,
            title: 'Auto-stop when leaving',
            subtitle: 'Finishes active reply, then stops GPU',
            value: s.autoStopOnLeave,
            onChanged: (v) => c.saveSettings(s.copyWith(autoStopOnLeave: v)),
          ),
          _hairline(),
          _navRow(
            icon: Icons.timer_outlined,
            title: 'Idle grace period',
            subtitle: '${s.idleStopSec}s before auto-stop',
            onTap: () => _openChoiceSheet<int>(
              title: 'Idle grace period',
              current: s.idleStopSec,
              items: const [
                (30, '30 seconds', 'Saves the most GPU quota'),
                (60, '60 seconds', 'Quick auto-stop'),
                (90, '90 seconds', 'Recommended default'),
                (120, '2 minutes', 'Good for switching apps briefly'),
                (180, '3 minutes', 'Relaxed timeout'),
                (300, '5 minutes', 'Keep GPU warm longer'),
              ],
              onSelect: (v) => c.saveSettings(s.copyWith(idleStopSec: v)),
            ),
          ),
          _hairline(),
          _navRow(
            icon: Icons.schedule_outlined,
            title: 'Safety max runtime',
            subtitle: '${s.maxRuntimeHours} ${s.maxRuntimeHours == 1 ? 'hour' : 'hours'} per session',
            onTap: () => _openChoiceSheet<int>(
              title: 'Safety max runtime',
              current: s.maxRuntimeHours,
              items: const [
                (1, '1 hour', null),
                (2, '2 hours', null),
                (3, '3 hours', 'Recommended cap'),
                (4, '4 hours', null),
                (5, '5 hours', null),
                (6, '6 hours', 'Maximum safety window'),
              ],
              onSelect: (v) => c.saveSettings(s.copyWith(maxRuntimeHours: v)),
            ),
          ),

          const SizedBox(height: 18),
          _sectionHeader('KAGGLE & CACHE'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      c.cacheDatasetReady
                          ? Icons.cloud_done_outlined
                          : c.cacheBuilding
                              ? Icons.downloading_rounded
                              : Icons.cloud_download_outlined,
                      size: 20,
                      color: c.cacheDatasetReady
                          ? UG.live
                          : c.cacheBuilding
                              ? UG.accent
                              : UG.textSecondary,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.cacheDatasetReady
                                ? 'Private model cache ready'
                                : c.cacheBuilding
                                    ? 'Building model cache · $cachePct%'
                                    : 'Model cache not built',
                            style: UG.sans(size: 14.5, weight: FontWeight.w500),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            c.cacheStatusText.isNotEmpty
                                ? c.cacheStatusText
                                : '${c.credentials?.username ?? 'user'}/${s.cacheDatasetSlug}',
                            style: UG.mono(size: 11.2, color: UG.textMuted),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (!c.cacheBuilding) ...[
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: c.buildModelCacheDataset,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          c.cacheError != null
                              ? 'Resume'
                              : c.cacheDatasetReady
                                  ? 'Rebuild'
                                  : 'Build',
                          style: UG.sans(
                            size: 13,
                            color: c.cacheError != null ? UG.warn : UG.accent,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (c.cacheBuilding) ...[
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: c.cacheProgress > 0.01 ? c.cacheProgress : null,
                      minHeight: 2.5,
                      backgroundColor: UG.borderSubtle,
                      color: UG.accent,
                    ),
                  ),
                ],
                if (c.cacheError != null && !c.cacheBuilding) ...[
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.only(left: 34),
                    child: Text(
                      c.cacheError!,
                      style: UG.mono(size: 11, color: UG.diffDel, height: 1.4),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.only(left: 34),
                    child: Text(
                      'Tap Resume to update the same cache notebook and continue from downloaded files.',
                      style: UG.sans(size: 11.8, color: UG.textMuted),
                    ),
                  ),
                ],
              ],
            ),
          ),
          _hairline(),
          _navRow(
            icon: Icons.refresh_rounded,
            title: 'Refresh quota & cache status',
            subtitle: c.quota != null
                ? '${c.quota!.gpuRemaining.toStringAsFixed(1)}h of ${c.quota!.gpuTotalHours.toStringAsFixed(0)}h GPU left'
                : 'Fetch latest Kaggle metadata',
            onTap: c.refreshAccountMeta,
          ),
          _hairline(),
          _navRow(
            icon: Icons.code_rounded,
            title: 'Inspect worker script',
            subtitle: 'Preview generated Python for ${s.kernelSlug}',
            onTap: _showWorkerPreview,
          ),

          const SizedBox(height: 18),
          _sectionHeader('CONNECTION'),
          _navRow(
            icon: Icons.link_rounded,
            title: 'Manual tunnel override',
            subtitle: s.manualTunnelUrl.isNotEmpty ? s.manualTunnelUrl : 'Not configured',
            subtitleMaxLines: 1,
            onTap: _openManualEndpointSheet,
          ),

          const SizedBox(height: 18),
          _sectionHeader('ACCOUNT'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
            child: Row(
              children: [
                const Icon(Icons.verified_user_outlined, size: 20, color: UG.textSecondary),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.credentials?.username ?? 'Not bound',
                        style: UG.mono(size: 13.5, weight: FontWeight.w500),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        c.credentials?.mode == KaggleAuthMode.bearerToken
                            ? 'KGAT bearer token · encrypted'
                            : 'Legacy kaggle.json key · encrypted',
                        style: UG.sans(size: 12.2, color: UG.textMuted),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _confirmUnbind,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text('Unbind', style: UG.sans(size: 13, color: UG.danger, weight: FontWeight.w500)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 6),
      child: Text(
        title,
        style: UG.mono(size: 10.5, color: UG.textMuted, weight: FontWeight.w600),
      ),
    );
  }

  Widget _hairline() => const Divider(height: 1, indent: 52, color: UG.borderSubtle);

  Widget _navRow({
    required IconData icon,
    required String title,
    required String subtitle,
    String? trailingText,
    int subtitleMaxLines = 2,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        child: Row(
          children: [
            Icon(icon, size: 20, color: UG.textSecondary),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: UG.sans(size: 14.5, weight: FontWeight.w500)),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: subtitleMaxLines,
                    overflow: TextOverflow.ellipsis,
                    style: UG.sans(size: 12.5, color: UG.textMuted),
                  ),
                ],
              ),
            ),
            if (trailingText != null) ...[
              const SizedBox(width: 8),
              Text(trailingText, style: UG.mono(size: 11, color: UG.textMuted)),
            ],
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded, size: 18, color: UG.textMuted),
          ],
        ),
      ),
    );
  }

  Widget _switchRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 14, 10),
        child: Row(
          children: [
            Icon(icon, size: 20, color: UG.textSecondary),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: UG.sans(size: 14.5, weight: FontWeight.w500)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: UG.sans(size: 12.5, color: UG.textMuted)),
                ],
              ),
            ),
            Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: const Color(0xFF090A0D),
              activeTrackColor: UG.whiteBtn,
              inactiveThumbColor: UG.textMuted,
              inactiveTrackColor: UG.surface2,
              trackOutlineColor: WidgetStateProperty.all(UG.border),
            ),
          ],
        ),
      ),
    );
  }
}
