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
                    BrandLogo(size: 52),
                    SizedBox(height: 16),
                    SizedBox(
                      width: 20,
                      height: 20,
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

          return _AntigravityShell(controller: _controller);
        },
      ),
    );
  }
}

class _AntigravityShell extends StatefulWidget {
  final AppController controller;
  const _AntigravityShell({required this.controller});

  @override
  State<_AntigravityShell> createState() => _AntigravityShellState();
}

enum _Pane { agent, files, console, runtime }

class _AntigravityShellState extends State<_AntigravityShell> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  _Pane _pane = _Pane.agent;

  String _titleFor(AppController c) {
    switch (_pane) {
      case _Pane.agent:
        return c.activeSession.title;
      case _Pane.files:
        return 'Workspace Files';
      case _Pane.console:
        return 'Console & GPU';
      case _Pane.runtime:
        return 'Runtime & Settings';
    }
  }

  String _shortAge(DateTime dt) {
    final d = DateTime.now().difference(dt);
    if (d.inMinutes < 1) return 'now';
    if (d.inMinutes < 60) return '${d.inMinutes}m';
    if (d.inHours < 24) return '${d.inHours}h';
    return '${d.inDays}d';
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final q = c.quota;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: UG.bg,
      drawer: _buildDrawer(c, q),
      body: SafeArea(
        child: Column(
          children: [
            // Exact Antigravity Minimal Header Bar (NO bottom nav bar!)
            Container(
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: const BoxDecoration(
                color: UG.bg,
                border: Border(bottom: BorderSide(color: UG.borderSubtle, width: 1)),
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(
                      _pane == _Pane.agent ? Icons.menu_rounded : Icons.arrow_back_rounded,
                      size: 21,
                      color: UG.textPrimary,
                    ),
                    onPressed: () {
                      if (_pane != _Pane.agent) {
                        setState(() => _pane = _Pane.agent);
                      } else {
                        _scaffoldKey.currentState?.openDrawer();
                      }
                    },
                  ),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => _scaffoldKey.currentState?.openDrawer(),
                      child: Text(
                        _titleFor(c),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UG.sans(size: 15.5, weight: FontWeight.w500, color: UG.textPrimary),
                      ),
                    ),
                  ),
                  // Cloud GPU Status Icon with live dot
                  IconButton(
                    tooltip: c.phase.label,
                    onPressed: () {
                      if (c.phase == RuntimePhase.offline || c.phase == RuntimePhase.error) {
                        c.wakeAgent();
                      } else if (c.phase != RuntimePhase.stopping) {
                        c.stopAgent();
                      }
                    },
                    icon: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(
                          c.phase == RuntimePhase.live ? Icons.cloud_done_outlined : Icons.cloud_outlined,
                          size: 20,
                          color: c.phase == RuntimePhase.live
                              ? UG.textPrimary
                              : c.phase.isBusy
                                  ? UG.warn
                                  : UG.textSecondary,
                        ),
                        Positioned(
                          right: -2,
                          bottom: -1,
                          child: StatusDot(phase: c.phase, size: 7),
                        ),
                      ],
                    ),
                  ),
                  // Files Pane Toggle
                  IconButton(
                    tooltip: 'Workspace Files',
                    onPressed: () => setState(() => _pane = _pane == _Pane.files ? _Pane.agent : _Pane.files),
                    icon: Icon(
                      Icons.folder_outlined,
                      size: 19.5,
                      color: _pane == _Pane.files ? UG.accent : UG.textSecondary,
                    ),
                  ),
                  // Console Pane Toggle
                  IconButton(
                    tooltip: 'Console & GPU Telemetry',
                    onPressed: () => setState(() => _pane = _pane == _Pane.console ? _Pane.agent : _Pane.console),
                    icon: Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 18.5,
                      color: _pane == _Pane.console ? UG.accent : UG.textSecondary,
                    ),
                  ),
                  // Overflow menu
                  PopupMenuButton<String>(
                    color: UG.surface2,
                    icon: const Icon(Icons.more_vert_rounded, size: 20, color: UG.textSecondary),
                    onSelected: (val) {
                      if (val == 'new') {
                        c.newSession();
                        setState(() => _pane = _Pane.agent);
                      } else if (val == 'clear') {
                        c.clearChat();
                      } else if (val == 'runtime') {
                        setState(() => _pane = _Pane.runtime);
                      } else if (val == 'stop') {
                        c.stopAgent();
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'new', child: Text('New conversation')),
                      const PopupMenuItem(value: 'clear', child: Text('Clear messages')),
                      const PopupMenuItem(value: 'runtime', child: Text('Runtime & settings')),
                      if (c.phase == RuntimePhase.live || c.phase.isBusy)
                        const PopupMenuItem(value: 'stop', child: Text('Stop GPU session')),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: GestureDetector(
                      onTap: () => setState(() => _pane = _Pane.runtime),
                      child: const BrandLogo(size: 28, rounded: true),
                    ),
                  ),
                ],
              ),
            ),

            // Active Pane Body
            Expanded(
              child: IndexedStack(
                index: _pane.index,
                children: [
                  AgentTab(
                    controller: c,
                    onOpenFiles: () => setState(() => _pane = _Pane.files),
                    onOpenConsole: () => setState(() => _pane = _Pane.console),
                    onOpenSettings: () => setState(() => _pane = _Pane.runtime),
                  ),
                  FilesTab(controller: c),
                  ConsoleTab(controller: c),
                  SettingsTab(controller: c),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Authentic Antigravity Slide-Out Drawer (matching reference screenshot 3)
  Widget _buildDrawer(AppController c, QuotaInfo? q) {
    return Drawer(
      width: MediaQuery.of(context).size.width * 0.84,
      backgroundColor: UG.bgPure,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drawer Top Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
              child: Row(
                children: [
                  const BrandLogo(size: 28, rounded: true),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: UG.surface1,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: UG.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.cloud_outlined, size: 15, color: UG.textSecondary),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'All sessions',
                              overflow: TextOverflow.ellipsis,
                              style: UG.sans(size: 13, weight: FontWeight.w500),
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: UG.textMuted),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.settings_outlined, size: 19, color: UG.textSecondary),
                    onPressed: () {
                      Navigator.pop(context);
                      setState(() => _pane = _Pane.runtime);
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, size: 19, color: UG.textSecondary),
                    onPressed: c.refreshAccountMeta,
                  ),
                ],
              ),
            ),

            // Core Navigation Rows
            _drawerRow(Icons.rocket_launch_outlined, 'Runtime & Models', () {
              Navigator.pop(context);
              setState(() => _pane = _Pane.runtime);
            }),
            _drawerRow(Icons.folder_outlined, 'Workspace Files', () {
              Navigator.pop(context);
              setState(() => _pane = _Pane.files);
            }),
            _drawerRow(Icons.terminal_rounded, 'Console & Telemetry', () {
              Navigator.pop(context);
              setState(() => _pane = _Pane.console);
            }),
            _drawerRow(
              Icons.bolt_rounded,
              c.cacheDatasetReady ? 'Model Cache (Ready)' : 'Build Model Cache (CPU)',
              () {
                Navigator.pop(context);
                if (!c.cacheBuilding) c.buildModelCacheDataset();
              },
              trailingColor: c.cacheDatasetReady ? UG.live : UG.textMuted,
            ),

            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Divider(),
            ),

            // Projects / Sessions Section
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 10, 6),
              child: Row(
                children: [
                  Text('Conversations', style: UG.sans(size: 12.5, color: UG.textMuted, weight: FontWeight.w500)),
                  const Spacer(),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.add_rounded, size: 19, color: UG.textSecondary),
                    onPressed: () {
                      c.newSession();
                      Navigator.pop(context);
                      setState(() => _pane = _Pane.agent);
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                itemCount: c.sessions.length,
                itemBuilder: (_, i) {
                  final s = c.sessions[i];
                  final active = s.id == c.activeChatId && _pane == _Pane.agent;
                  return ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    tileColor: active ? UG.surface1 : Colors.transparent,
                    leading: Icon(
                      Icons.cloud_outlined,
                      size: 16,
                      color: active ? UG.textPrimary : UG.textMuted,
                    ),
                    title: Text(
                      s.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UG.sans(
                        size: 13.8,
                        color: active ? UG.textPrimary : UG.textSecondary,
                        weight: active ? FontWeight.w500 : FontWeight.w400,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (active && c.phase == RuntimePhase.live)
                          const Padding(
                            padding: EdgeInsets.only(right: 8),
                            child: CircleAvatar(radius: 3.5, backgroundColor: UG.accent),
                          ),
                        Text(
                          _shortAge(s.updatedAt),
                          style: UG.mono(size: 11, color: UG.textMuted),
                        ),
                      ],
                    ),
                    onTap: () {
                      c.selectSession(s.id);
                      Navigator.pop(context);
                      setState(() => _pane = _Pane.agent);
                    },
                    onLongPress: () => c.deleteSession(s.id),
                  );
                },
              ),
            ),

            // Footer Host Node (matching Antigravity's "ec2amaz-... · Offline" row!)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 14, 14),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: UG.borderSubtle)),
              ),
              child: InkWell(
                onTap: () {
                  Navigator.pop(context);
                  if (c.phase == RuntimePhase.offline || c.phase == RuntimePhase.error) {
                    c.wakeAgent();
                  } else {
                    setState(() => _pane = _Pane.console);
                  }
                },
                borderRadius: BorderRadius.circular(10),
                child: Row(
                  children: [
                    const Icon(Icons.memory_rounded, size: 17, color: UG.textMuted),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'kaggle-t4x2 · ${c.phase.label}',
                            style: UG.mono(size: 12, color: UG.textSecondary),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${c.credentials?.username ?? "unbound"} · ${q != null ? "${q.gpuRemaining.toStringAsFixed(1)}h left" : "30h tier"}',
                            style: UG.sans(size: 11, color: UG.textMuted),
                          ),
                        ],
                      ),
                    ),
                    StatusDot(phase: c.phase, size: 8),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _drawerRow(IconData icon, String label, VoidCallback onTap, {Color? trailingColor}) {
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18),
      leading: Icon(icon, size: 19, color: trailingColor ?? UG.textSecondary),
      title: Text(label, style: UG.sans(size: 14, color: UG.textPrimary, weight: FontWeight.w400)),
      onTap: onTap,
    );
  }
}
