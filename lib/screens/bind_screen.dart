import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/app_controller.dart';
import '../theme/ungravity_theme.dart';
import '../widgets/brand_mark.dart';

/// Flat, minimal Antigravity-style Kaggle binding screen.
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
      creds = KaggleCredentials(
        username: u,
        secret: t,
        mode: t.startsWith('KGAT_') ? KaggleAuthMode.bearerToken : KaggleAuthMode.legacyKey,
      );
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
          padding: const EdgeInsets.fromLTRB(22, 34, 22, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const BrandLogo(size: 40),
              const SizedBox(height: 22),
              Text('Sign in to Kaggle', style: UG.display(size: 24, weight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text(
                'UnGravity binds directly to your Kaggle account to provision, resume, and auto-stop your private T4 × 2 coding agent.',
                style: UG.sans(size: 14, color: UG.textSecondary, height: 1.5),
              ),
              const SizedBox(height: 26),

              // Minimal underline mode switcher
              Container(
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: UG.borderSubtle, width: 1)),
                ),
                child: Row(
                  children: [
                    _tab('API Token / Key', KaggleAuthMode.bearerToken),
                    const SizedBox(width: 22),
                    _tab('kaggle.json', KaggleAuthMode.legacyKey),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              if (_mode == KaggleAuthMode.bearerToken) ...[
                Text('Username', style: UG.sans(size: 12.5, color: UG.textSecondary)),
                const SizedBox(height: 6),
                TextField(
                  controller: _userCtrl,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  style: UG.mono(size: 13.5),
                  decoration: const InputDecoration(
                    hintText: 'kaggle_username',
                    fillColor: UG.composerBg,
                  ),
                ),
                const SizedBox(height: 14),
                Text('Token or Legacy Key', style: UG.sans(size: 12.5, color: UG.textSecondary)),
                const SizedBox(height: 6),
                TextField(
                  controller: _tokenCtrl,
                  obscureText: _obscure,
                  autocorrect: false,
                  style: UG.mono(size: 13.5),
                  decoration: InputDecoration(
                    hintText: 'KGAT_… or 32-char key',
                    fillColor: UG.composerBg,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                        size: 18,
                        color: UG.textMuted,
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ),
              ] else ...[
                Text('Paste kaggle.json', style: UG.sans(size: 12.5, color: UG.textSecondary)),
                const SizedBox(height: 6),
                TextField(
                  controller: _jsonCtrl,
                  maxLines: 5,
                  style: UG.mono(size: 12.5),
                  decoration: const InputDecoration(
                    hintText: '{"username":"your_name","key":"..."}',
                    fillColor: UG.composerBg,
                  ),
                ),
              ],

              if (_error != null) ...[
                const SizedBox(height: 14),
                Text(_error!, style: UG.mono(size: 12, color: UG.diffDel, height: 1.4)),
              ],

              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: FilledButton(
                  onPressed: _loading ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: UG.whiteBtn,
                    foregroundColor: const Color(0xFF090A0D),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                  ),
                  child: _loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF090A0D)),
                        )
                      : Text(
                          'Continue',
                          style: UG.sans(size: 14.5, weight: FontWeight.w600, color: const Color(0xFF090A0D)),
                        ),
                ),
              ),

              const SizedBox(height: 30),
              const Divider(),
              const SizedBox(height: 16),
              Text(
                'How to get credentials',
                style: UG.sans(size: 13, color: UG.textPrimary, weight: FontWeight.w500),
              ),
              const SizedBox(height: 10),
              _note('1.', 'Open kaggle.com/settings and verify your phone number.'),
              _note('2.', 'Under API Tokens, generate a new KGAT_ token (or legacy key).'),
              _note('3.', 'Stored encrypted on-device. Never sent anywhere except Kaggle.'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tab(String label, KaggleAuthMode mode) {
    final active = _mode == mode;
    return GestureDetector(
      onTap: () => setState(() {
        _mode = mode;
        _error = null;
      }),
      child: Container(
        padding: const EdgeInsets.only(bottom: 10),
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
            color: active ? UG.textPrimary : UG.textMuted,
            weight: active ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }

  Widget _note(String n, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 20,
            child: Text(n, style: UG.mono(size: 12, color: UG.textMuted)),
          ),
          Expanded(
            child: Text(text, style: UG.sans(size: 12.8, color: UG.textSecondary, height: 1.4)),
          ),
        ],
      ),
    );
  }
}
