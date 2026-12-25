import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/app_controller.dart';
import '../theme/ungravity_theme.dart';
import '../widgets/brand_mark.dart';

class BindKaggleScreen extends StatefulWidget {
  final AppController controller;
  final VoidCallback? onBound;

  const BindKaggleScreen({super.key, required this.controller, this.onBound});

  @override
  State<BindKaggleScreen> createState() => _BindKaggleScreenState();
}

class _BindKaggleScreenState extends State<BindKaggleScreen> {
  KaggleAuthMode _mode = KaggleAuthMode.bearerToken;
  final _userCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();
  final _jsonCtrl = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _userCtrl.dispose();
    _tokenCtrl.dispose();
    _jsonCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    KaggleCredentials? creds;
    if (_mode == KaggleAuthMode.bearerToken) {
      final u = _userCtrl.text.trim();
      final t = _tokenCtrl.text.trim();
      if (u.isEmpty || t.isEmpty) {
        setState(() {
          _loading = false;
          _error = 'Enter both your Kaggle username and API token/key.';
        });
        return;
      }
      final detectedMode = t.startsWith('KGAT_')
          ? KaggleAuthMode.bearerToken
          : KaggleAuthMode.legacyKey;
      creds = KaggleCredentials(username: u, secret: t, mode: detectedMode);
    } else {
      try {
        final map = jsonDecode(_jsonCtrl.text.trim()) as Map<String, dynamic>;
        final u = (map['username'] ?? '').toString().trim();
        final k = (map['key'] ?? '').toString().trim();
        if (u.isEmpty || k.isEmpty) {
          throw Exception('JSON must contain "username" and "key".');
        }
        creds = KaggleCredentials(username: u, secret: k, mode: KaggleAuthMode.legacyKey);
      } catch (e) {
        setState(() {
          _loading = false;
          _error = 'Invalid kaggle.json: $e';
        });
        return;
      }
    }

    final err = await widget.controller.bindKaggle(creds);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _loading = false;
        _error = err;
      });
    } else {
      setState(() => _loading = false);
      widget.onBound?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: UG.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 28, 22, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const BrandLogo(size: 46),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('UnGravity', style: UG.display(size: 26)),
                      Text(
                        'Autonomous Kaggle Coding Agent',
                        style: UG.sans(size: 13, color: UG.textSecondary),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Text(
                'Connect your Kaggle account',
                style: UG.display(size: 20, weight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                'UnGravity creates, launches, and shuts down your private T4 × 2 agent notebook automatically. Credentials stay encrypted on your device.',
                style: UG.sans(size: 13.5, color: UG.textSecondary, height: 1.5),
              ),
              const SizedBox(height: 22),

              // Auth Mode Switcher
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: UG.surface1,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: UG.border),
                ),
                child: Row(
                  children: [
                    _modeBtn('API Token (KGAT_)', KaggleAuthMode.bearerToken),
                    _modeBtn('Legacy kaggle.json', KaggleAuthMode.legacyKey),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              if (_mode == KaggleAuthMode.bearerToken) ...[
                Text('Kaggle Username', style: UG.sans(size: 12.5, color: UG.textSecondary, weight: FontWeight.w500)),
                const SizedBox(height: 6),
                TextField(
                  controller: _userCtrl,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  style: UG.mono(size: 13.5),
                  decoration: const InputDecoration(
                    hintText: 'e.g. your_username',
                    prefixIcon: Icon(Icons.person_outline_rounded, size: 19, color: UG.textMuted),
                  ),
                ),
                const SizedBox(height: 14),
                Text('API Token', style: UG.sans(size: 12.5, color: UG.textSecondary, weight: FontWeight.w500)),
                const SizedBox(height: 6),
                TextField(
                  controller: _tokenCtrl,
                  obscureText: _obscure,
                  autocorrect: false,
                  style: UG.mono(size: 13.5),
                  decoration: InputDecoration(
                    hintText: 'KGAT_... or legacy API key',
                    prefixIcon: const Icon(Icons.key_rounded, size: 19, color: UG.textMuted),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                        size: 19,
                        color: UG.textMuted,
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ),
              ] else ...[
                Text('Paste kaggle.json contents', style: UG.sans(size: 12.5, color: UG.textSecondary, weight: FontWeight.w500)),
                const SizedBox(height: 6),
                TextField(
                  controller: _jsonCtrl,
                  maxLines: 5,
                  style: UG.mono(size: 12.5),
                  decoration: const InputDecoration(
                    hintText: '{"username":"your_name","key":"32char_api_key"}',
                  ),
                ),
              ],

              if (_error != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: UG.dangerSoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: UG.danger.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.error_outline_rounded, color: UG.danger, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_error!, style: UG.sans(size: 12.5, color: const Color(0xFFFDA4AF))),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton(
                  onPressed: _loading ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: UG.accent,
                    foregroundColor: const Color(0xFF04131E),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: _loading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.2, color: Color(0xFF04131E)),
                        )
                      : Text(
                          'Verify & Bind Kaggle',
                          style: UG.sans(size: 14.5, weight: FontWeight.w600, color: const Color(0xFF04131E)),
                        ),
                ),
              ),

              const SizedBox(height: 26),
              SurfaceCard(
                color: UG.surface1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.bolt_rounded, size: 16, color: UG.accent),
                        const SizedBox(width: 6),
                        Text('Where to get your token', style: UG.sans(size: 13, weight: FontWeight.w600)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _step('1', 'Open kaggle.com/settings on your browser'),
                    _step('2', 'Ensure your phone number is verified (unlocks GPU + Internet)'),
                    _step('3', 'Under API Tokens, click Generate New Token (or Legacy API Key)'),
                    _step('4', 'Paste it above — UnGravity handles everything else automatically'),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: const [
                    MetaChip(text: 'T4 × 2 · 32GB', icon: Icons.memory_rounded),
                    MetaChip(text: 'Auto-Stop', icon: Icons.power_settings_new_rounded),
                    MetaChip(text: 'Encrypted', icon: Icons.lock_outline_rounded),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _modeBtn(String label, KaggleAuthMode mode) {
    final active = _mode == mode;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() {
          _mode = mode;
          _error = null;
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: active ? UG.surface3 : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            border: active ? Border.all(color: UG.border) : null,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: UG.sans(
              size: 12.2,
              weight: active ? FontWeight.w600 : FontWeight.w500,
              color: active ? UG.textPrimary : UG.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _step(String num, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 19,
            height: 19,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: UG.surface3,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(num, style: UG.mono(size: 10.5, color: UG.accent, weight: FontWeight.w600)),
          ),
          const SizedBox(width: 9),
          Expanded(child: Text(text, style: UG.sans(size: 12.5, color: UG.textSecondary, height: 1.35))),
        ],
      ),
    );
  }
}
