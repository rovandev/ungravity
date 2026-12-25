import 'package:material_ui/material_ui.dart';

import 'models/models.dart';
import 'screens/agent_tab.dart';
import 'screens/bind_screen.dart';
import 'screens/console_tab.dart';
import 'screens/files_tab.dart';
import 'screens/settings_tab.dart';
import 'state/app_controller.dart';
import 'theme/ungravity_theme.dart';
import 'widgets/brand_mark.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const UnGravityApp());
}

class UnGravityApp extends StatefulWidget {
  const UnGravityApp({super.key});

  @override
  State<UnGravityApp> createState() => _UnGravityAppState();
}

class _UnGravityAppState extends State<UnGravityApp> with WidgetsBindingObserver {
  final AppController _controller = AppController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.init();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isForeground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _controller.onLifecycleChanged(isForeground);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'UnGravity',
      debugShowCheckedModeBanner: false,
      theme: UG.darkTheme(),
      home: ListenableBuilder(
        listenable: _controller,
        builder: (_, _) {
          if (!_controller.initialized) {
            return const Scaffold(
              backgroundColor: UG.bg,
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    BrandLogo(size: 56),
                    SizedBox(height: 16),
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2, color: UG.accent),
                    ),
                  ],
                ),
              ),
            );
          }

          if (_controller.credentials == null) {
            return BindKaggleScreen(controller: _controller);
          }

          return _WorkspaceShell(controller: _controller);
        },
      ),
    );
  }
}

class _WorkspaceShell extends StatefulWidget {
  final AppController controller;
  const _WorkspaceShell({required this.controller});

  @override
  State<_WorkspaceShell> createState() => _WorkspaceShellState();
}

class _WorkspaceShellState extends State<_WorkspaceShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final q = c.quota;

    return Scaffold(
      backgroundColor: UG.bg,
      body: SafeArea(
        child: Column(
          children: [
            // Compact Obsidian Top Status Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: const BoxDecoration(
                color: UG.bg,
                border: Border(bottom: BorderSide(color: UG.borderSubtle, width: 1)),
              ),
              child: Row(
                children: [
                  const BrandLogo(size: 30),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text('UnGravity', style: UG.display(size: 16.5)),
                            const SizedBox(width: 8),
                            StatusDot(phase: c.phase, size: 7.5),
                          ],
                        ),
                        Text(
                          c.phase.label,
                          style: UG.mono(size: 10.8, color: UG.textSecondary, height: 1.15),
                        ),
                      ],
                    ),
                  ),
                  if (q != null) ...[
                    MetaChip(
                      text: '${q.gpuRemaining.toStringAsFixed(1)}h',
                      icon: Icons.bolt_rounded,
                      color: q.gpuRemaining < 3 ? UG.danger : UG.textSecondary,
                    ),
                    const SizedBox(width: 8),
                  ],
                  // Wake / Sleep GPU Power Button
                  InkWell(
                    onTap: () {
                      if (c.phase == RuntimePhase.offline || c.phase == RuntimePhase.error) {
                        c.wakeAgent();
                      } else if (c.phase != RuntimePhase.stopping) {
                        c.stopAgent();
                      }
                    },
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: c.phase == RuntimePhase.live
                            ? UG.dangerSoft
                            : c.phase.isBusy
                                ? UG.warnSoft
                                : UG.accentSoft,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: c.phase == RuntimePhase.live
                              ? UG.danger.withValues(alpha: 0.4)
                              : c.phase.isBusy
                                  ? UG.warn.withValues(alpha: 0.4)
                                  : UG.accent.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Icon(
                        Icons.power_settings_new_rounded,
                        size: 18,
                        color: c.phase == RuntimePhase.live
                            ? UG.danger
                            : c.phase.isBusy
                                ? UG.warn
                                : UG.accent,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Active Tab Body
            Expanded(
              child: IndexedStack(
                index: _tab,
                children: [
                  AgentTab(
                    controller: c,
                    onOpenSettings: () => setState(() => _tab = 3),
                  ),
                  FilesTab(controller: c),
                  ConsoleTab(controller: c),
                  SettingsTab(controller: c),
                ],
              ),
            ),

            // Sleek Bottom Navigation Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: const BoxDecoration(
                color: UG.surface1,
                border: Border(top: BorderSide(color: UG.borderSubtle, width: 1)),
              ),
              child: Row(
                children: [
                  _navItem(0, Icons.auto_awesome_outlined, Icons.auto_awesome_rounded, 'Agent'),
                  _navItem(1, Icons.folder_outlined, Icons.folder_rounded, 'Files'),
                  _navItem(2, Icons.terminal_outlined, Icons.terminal_rounded, 'Console'),
                  _navItem(3, Icons.tune_outlined, Icons.tune_rounded, 'Runtime'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _navItem(int idx, IconData icon, IconData activeIcon, String label) {
    final active = _tab == idx;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _tab = idx),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                active ? activeIcon : icon,
                size: 21,
                color: active ? UG.accent : UG.textMuted,
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: UG.sans(
                  size: 11,
                  weight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? UG.textPrimary : UG.textMuted,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
