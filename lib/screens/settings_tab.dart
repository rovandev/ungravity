import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/app_controller.dart';
import '../theme/ungravity_theme.dart';
import '../widgets/brand_mark.dart';

class SettingsTab extends StatefulWidget {
  final AppController controller;

  const SettingsTab({super.key, required this.controller});

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  final _repoCtrl = TextEditingController();
  final _fileCtrl = TextEditingController();
  final _manualUrlCtrl = TextEditingController();
  final _manualTokCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final s = widget.controller.settings;
    _repoCtrl.text = s.customRepoId;
    _fileCtrl.text = s.customFilename;
    _manualUrlCtrl.text = s.manualTunnelUrl;
    _manualTokCtrl.text = s.manualSessionToken;
  }

  @override
  void dispose() {
    _repoCtrl.dispose();
    _fileCtrl.dispose();
    _manualUrlCtrl.dispose();
    _manualTokCtrl.dispose();
    super.dispose();
  }

  void _showWorkerPreview() {
    final code = widget.controller.previewWorkerScript();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: UG.surface1,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        side: BorderSide(color: UG.border),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        maxChildSize: 0.94,
        builder: (_, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
              child: Row(
                children: [
                  Text('Generated Kaggle Worker', style: UG.display(size: 16)),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: code));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Worker Python script copied!')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 15),
                    label: const Text('Copy'),
                  ),
                ],
              ),
            ),
            const Divider(),
            Expanded(
              child: SingleChildScrollView(
                controller: scrollCtrl,
                padding: const EdgeInsets.all(14),
                child: SelectableText(
                  code,
                  style: UG.mono(size: 11, color: const Color(0xFFCBD5E1), height: 1.4),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final s = c.settings;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 30),
      children: [
        _section('MODEL & RUNTIME'),
        SurfaceCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              for (final p in ModelPreset.defaults) ...[
                InkWell(
                  onTap: () => c.saveSettings(s.copyWith(modelPresetId: p.id)),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: s.modelPresetId == p.id ? UG.accentSoft : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: s.modelPresetId == p.id ? UG.accent.withValues(alpha: 0.5) : Colors.transparent,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          s.modelPresetId == p.id
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_unchecked_rounded,
                          size: 19,
                          color: s.modelPresetId == p.id ? UG.accent : UG.textMuted,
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
                        MetaChip(text: p.sizeLabel),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 4),
              ],
              if (s.modelPresetId == 'custom') ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _repoCtrl,
                  style: UG.mono(size: 12),
                  decoration: const InputDecoration(labelText: 'Hugging Face Repo ID', hintText: 'owner/model-GGUF'),
                  onChanged: (v) => c.saveSettings(s.copyWith(customRepoId: v)),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _fileCtrl,
                  style: UG.mono(size: 12),
                  decoration: const InputDecoration(labelText: 'GGUF Filename', hintText: 'model.Q4_K_M.gguf'),
                  onChanged: (v) => c.saveSettings(s.copyWith(customFilename: v)),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Text('Context Window', style: UG.sans(size: 13, color: UG.textSecondary)),
                  const Spacer(),
                  for (final ctx in [8192, 16384, 32768, 65536])
                    Padding(
                      padding: const EdgeInsets.only(left: 5),
                      child: ChoiceChip(
                        label: Text('${ctx ~/ 1024}K', style: UG.mono(size: 11)),
                        selected: s.ctxLen == ctx,
                        selectedColor: UG.accentSoft,
                        backgroundColor: UG.surface2,
                        side: BorderSide(color: s.ctxLen == ctx ? UG.accent : UG.border),
                        onSelected: (_) => c.saveSettings(s.copyWith(ctxLen: ctx)),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        _section('AUTO-WAKE & AUTO-STOP'),
        SurfaceCard(
          child: Column(
            children: [
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: s.autoWakeOnOpen,
                onChanged: (v) => c.saveSettings(s.copyWith(autoWakeOnOpen: v)),
                title: Text('Auto-Wake on App Open', style: UG.sans(size: 13.5, weight: FontWeight.w500)),
                subtitle: Text('Automatically start Kaggle GPU when opening UnGravity', style: UG.sans(size: 11.8, color: UG.textSecondary)),
                activeThumbColor: UG.accent,
              ),
              const Divider(),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: s.autoStopOnLeave,
                onChanged: (v) => c.saveSettings(s.copyWith(autoStopOnLeave: v)),
                title: Text('Auto-Stop When Leaving App', style: UG.sans(size: 13.5, weight: FontWeight.w500)),
                subtitle: Text('Waits for active response to finish, then stops GPU', style: UG.sans(size: 11.8, color: UG.textSecondary)),
                activeThumbColor: UG.live,
              ),
              const Divider(),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Idle Grace Period', style: UG.sans(size: 13, color: UG.textSecondary)),
                  Text('${s.idleStopSec}s', style: UG.mono(size: 12.5, color: UG.accent, weight: FontWeight.w600)),
                ],
              ),
              Slider(
                value: s.idleStopSec.toDouble(),
                min: 30,
                max: 300,
                divisions: 9,
                activeColor: UG.accent,
                inactiveColor: UG.surface3,
                onChanged: (v) => c.saveSettings(s.copyWith(idleStopSec: v.round())),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Safety Max Runtime', style: UG.sans(size: 13, color: UG.textSecondary)),
                  Text('${s.maxRuntimeHours} hrs', style: UG.mono(size: 12.5, color: UG.textPrimary)),
                ],
              ),
              Slider(
                value: s.maxRuntimeHours.toDouble(),
                min: 1,
                max: 6,
                divisions: 5,
                activeColor: UG.accent,
                inactiveColor: UG.surface3,
                onChanged: (v) => c.saveSettings(s.copyWith(maxRuntimeHours: v.round())),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        _section('FAST BOOT CACHE & TRANSPARENCY'),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    c.cacheDatasetReady ? Icons.check_circle_rounded : Icons.cloud_download_outlined,
                    size: 18,
                    color: c.cacheDatasetReady ? UG.live : UG.warn,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.cacheDatasetReady ? 'Private Model Cache Ready' : 'Model Cache Not Built Yet',
                          style: UG.sans(size: 13.5, weight: FontWeight.w600),
                        ),
                        Text(
                          c.cacheStatusText.isNotEmpty
                              ? c.cacheStatusText
                              : '${c.credentials?.username ?? "user"}/${s.cacheDatasetSlug}',
                          style: UG.mono(size: 11, color: UG.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: c.cacheBuilding ? null : c.buildModelCacheDataset,
                icon: const Icon(Icons.bolt_rounded, size: 17),
                label: Text(c.cacheBuilding ? 'Building Cache on CPU...' : 'Build/Update Model Cache (CPU · 0 GPU hrs)'),
                style: OutlinedButton.styleFrom(side: const BorderSide(color: UG.border)),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _showWorkerPreview,
                icon: const Icon(Icons.code_rounded, size: 17),
                label: const Text('Inspect Generated Kaggle Worker Script'),
                style: OutlinedButton.styleFrom(side: const BorderSide(color: UG.border)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        _section('MANUAL TUNNEL OVERRIDE'),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _manualUrlCtrl,
                style: UG.mono(size: 12),
                decoration: const InputDecoration(
                  labelText: 'Tunnel URL',
                  hintText: 'https://xxxx.trycloudflare.com',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _manualTokCtrl,
                style: UG.mono(size: 12),
                decoration: const InputDecoration(
                  labelText: 'Session Bearer Token',
                  hintText: 'ug_...',
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () async {
                  await c.saveSettings(s.copyWith(
                    manualTunnelUrl: _manualUrlCtrl.text.trim(),
                    manualSessionToken: _manualTokCtrl.text.trim(),
                  ));
                  final ok = await c.connectManual(_manualUrlCtrl.text.trim(), _manualTokCtrl.text.trim());
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(ok ? 'Connected to manual tunnel!' : 'Connection failed.')),
                  );
                },
                style: FilledButton.styleFrom(
                  backgroundColor: UG.surface3,
                  foregroundColor: UG.textPrimary,
                ),
                child: const Text('Connect Manual Endpoint'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        _section('KAGGLE ACCOUNT'),
        SurfaceCard(
          child: Row(
            children: [
              const Icon(Icons.verified_user_outlined, size: 20, color: UG.live),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.credentials?.username ?? 'Not bound', style: UG.mono(size: 13, weight: FontWeight.w600)),
                    Text(
                      c.credentials?.mode == KaggleAuthMode.bearerToken
                          ? 'KGAT Bearer Token (encrypted)'
                          : 'Legacy kaggle.json Key (encrypted)',
                      style: UG.sans(size: 11.5, color: UG.textSecondary),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: c.unbindKaggle,
                child: Text('Unbind', style: UG.sans(size: 13, color: UG.danger, weight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _section(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 7),
      child: Text(
        title,
        style: UG.mono(size: 10.5, color: UG.textMuted, weight: FontWeight.w600),
      ),
    );
  }
}
