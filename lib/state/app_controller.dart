import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../services/agent_client.dart';
import '../services/kaggle_api.dart';
import '../services/kaggle_worker_script.dart';

class AppController extends ChangeNotifier {
  static const _kCredsKey = 'ungravity_kaggle_creds';
  static const _kSettingsKey = 'ungravity_settings';
  static const _kLastSessionKey = 'ungravity_active_session';
  static const _kSessionsKey = 'ungravity_chat_sessions';

  final FlutterSecureStorage _secure = const FlutterSecureStorage();
  final KaggleApi _kaggle = KaggleApi();

  bool initialized = false;
  KaggleCredentials? credentials;
  AppSettings settings = const AppSettings();
  QuotaInfo? quota;
  bool cacheDatasetReady = false;

  RuntimePhase phase = RuntimePhase.offline;
  String statusMessage = 'Ready to wake Kaggle T4 × 2';
  String? errorMessage;
  int bootElapsedSec = 0;
  final List<String> bootLogs = [];

  String? activeTunnelUrl;
  String? activeSessionToken;
  AgentClient? _agent;
  TelemetryData? telemetry;

  // Multi-session conversation state (persisted locally!)
  final List<ChatSession> sessions = [];
  String activeChatId = '';
  bool isGenerating = false;

  ChatSession get activeSession {
    final existing = sessions.where((s) => s.id == activeChatId);
    if (existing.isNotEmpty) return existing.first;
    final fresh = ChatSession(id: 'c_${DateTime.now().microsecondsSinceEpoch}', title: 'New session');
    sessions.insert(0, fresh);
    activeChatId = fresh.id;
    return fresh;
  }

  List<AgentMessage> get messages => activeSession.messages;

  // Workspace explorer state
  String currentDir = '.';
  List<WorkspaceEntry> files = [];
  bool filesLoading = false;
  String? openedFilePath;
  String openedFileContent = '';
  bool fileSaving = false;

  // Terminal state
  final List<TerminalEntry> terminalHistory = [];
  bool terminalRunning = false;

  // Cache builder state
  bool cacheBuilding = false;
  String cacheStatusText = '';

  // Timers & subscriptions
  Timer? _heartbeatTimer;
  Timer? _healthTimer;
  Timer? _statusPollTimer;
  Timer? _bootTimer;
  StreamSubscription<Map<String, dynamic>>? _beaconSub;
  StreamSubscription<Map<String, dynamic>>? _cacheBeaconSub;
  StreamSubscription<Map<String, dynamic>>? _agentSub;

  String? _activeBeaconTopic;
  DateTime? _lastLaunchTime;
  bool _appInForeground = true;

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final settingsStr = prefs.getString(_kSettingsKey);
      if (settingsStr != null && settingsStr.isNotEmpty) {
        settings = AppSettings.fromJson(jsonDecode(settingsStr) as Map<String, dynamic>);
      }
      final credsStr = await _secure.read(key: _kCredsKey);
      if (credsStr != null && credsStr.isNotEmpty) {
        credentials = KaggleCredentials.fromJson(jsonDecode(credsStr) as Map<String, dynamic>);
      }
      final sessRaw = prefs.getString(_kSessionsKey);
      if (sessRaw != null && sessRaw.isNotEmpty) {
        final list = jsonDecode(sessRaw) as List<dynamic>;
        sessions
          ..clear()
          ..addAll(list.map((e) => ChatSession.fromJson(Map<String, dynamic>.from(e as Map))));
      }
      if (sessions.isEmpty) {
        final first = ChatSession(id: 'c_${DateTime.now().microsecondsSinceEpoch}', title: 'New session');
        sessions.add(first);
      }
      activeChatId = sessions.first.id;
    } catch (_) {
      if (sessions.isEmpty) {
        final first = ChatSession(id: 'c_${DateTime.now().microsecondsSinceEpoch}', title: 'New session');
        sessions.add(first);
        activeChatId = first.id;
      }
    }

    initialized = true;
    notifyListeners();

    if (credentials != null) {
      await refreshAccountMeta();
      final reconnected = await _tryReconnectPreviousSession();
      if (!reconnected && settings.autoWakeOnOpen) {
        Future.delayed(const Duration(milliseconds: 350), () {
          if (_appInForeground && phase == RuntimePhase.offline) {
            wakeAgent();
          }
        });
      }
    }
  }

  Future<void> _persistSessions() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final capped = sessions.take(30).map((s) => s.toJson()).toList();
      await prefs.setString(_kSessionsKey, jsonEncode(capped));
    } catch (_) {}
  }

  void newSession() {
    final fresh = ChatSession(
      id: 'c_${DateTime.now().microsecondsSinceEpoch}',
      title: 'New session',
    );
    sessions.insert(0, fresh);
    activeChatId = fresh.id;
    notifyListeners();
    unawaited(_persistSessions());
  }

  void selectSession(String id) {
    if (activeChatId == id) return;
    activeChatId = id;
    notifyListeners();
  }

  void deleteSession(String id) {
    sessions.removeWhere((s) => s.id == id);
    if (sessions.isEmpty) {
      newSession();
      return;
    }
    if (activeChatId == id) activeChatId = sessions.first.id;
    notifyListeners();
    unawaited(_persistSessions());
  }

  Future<void> _tryPersistActiveConnection() async {
    final prefs = await SharedPreferences.getInstance();
    if (activeTunnelUrl != null && activeSessionToken != null) {
      await prefs.setString(
        _kLastSessionKey,
        jsonEncode({'url': activeTunnelUrl, 'token': activeSessionToken}),
      );
    } else {
      await prefs.remove(_kLastSessionKey);
    }
  }

  Future<bool> _tryReconnectPreviousSession() async {
    if (settings.manualTunnelUrl.trim().isNotEmpty &&
        settings.manualSessionToken.trim().isNotEmpty) {
      return _connectToTunnel(
        settings.manualTunnelUrl.trim(),
        settings.manualSessionToken.trim(),
        silent: true,
      );
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kLastSessionKey);
      if (raw == null || raw.isEmpty) return false;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final url = (data['url'] ?? '').toString();
      final token = (data['token'] ?? '').toString();
      if (url.isEmpty || token.isEmpty) return false;
      return await _connectToTunnel(url, token, silent: true);
    } catch (_) {
      return false;
    }
  }

  Future<void> saveSettings(AppSettings updated) async {
    settings = updated;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSettingsKey, jsonEncode(settings.toJson()));
  }

  Future<String?> bindKaggle(KaggleCredentials creds) async {
    try {
      await _kaggle.verifyCredentials(creds);
      credentials = creds;
      await _secure.write(key: _kCredsKey, value: jsonEncode(creds.toJson()));
      notifyListeners();
      await refreshAccountMeta();
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  Future<void> unbindKaggle() async {
    _stopTimers();
    _beaconSub?.cancel();
    credentials = null;
    quota = null;
    cacheDatasetReady = false;
    activeTunnelUrl = null;
    activeSessionToken = null;
    _agent = null;
    telemetry = null;
    phase = RuntimePhase.offline;
    statusMessage = 'Not bound';
    await _secure.delete(key: _kCredsKey);
    await _tryPersistActiveConnection();
    notifyListeners();
  }

  Future<void> refreshAccountMeta() async {
    if (credentials == null) return;
    final results = await Future.wait([
      _kaggle.fetchQuota(credentials!),
      _kaggle.datasetExists(credentials!, settings.cacheDatasetSlug),
    ]);
    quota = results[0] as QuotaInfo?;
    cacheDatasetReady = results[1] as bool;
    notifyListeners();
  }

  String _randomToken(int bytesLen) {
    final rng = Random.secure();
    final bytes = List<int>.generate(bytesLen, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  void _addBootLog(String line) {
    final ts = DateTime.now();
    final stamp =
        '${ts.hour.toString().padLeft(2, '0')}:${ts.minute.toString().padLeft(2, '0')}:${ts.second.toString().padLeft(2, '0')}';
    bootLogs.add('[$stamp] $line');
    if (bootLogs.length > 80) bootLogs.removeAt(0);
    notifyListeners();
  }

  void _listenToBeacon(String topic, String sessionToken, DateTime since) {
    _beaconSub?.cancel();
    _activeBeaconTopic = topic;
    _lastLaunchTime = since;
    _beaconSub = _kaggle
        .watchBeacons(topic: topic, sessionToken: sessionToken, since: since)
        .listen(
      (event) async {
        final ev = (event['event'] ?? '').toString();
        if (ev == 'status') {
          final p = (event['phase'] ?? '').toString();
          final msg = (event['message'] ?? '').toString();
          if (p == 'booting') phase = RuntimePhase.bootingVm;
          if (p == 'loading_model') phase = RuntimePhase.loadingModel;
          if (p == 'opening_tunnel') phase = RuntimePhase.openingTunnel;
          if (msg.isNotEmpty) {
            statusMessage = msg;
            _addBootLog(msg);
          }
          notifyListeners();
        } else if (ev == 'ready') {
          final url = (event['url'] ?? '').toString();
          if (url.isNotEmpty) {
            _addBootLog('Tunnel ready (${event['engine'] ?? 'llm'}): $url');
            await _connectToTunnel(url, sessionToken);
          }
        } else if (ev == 'error') {
          _bootTimer?.cancel();
          _statusPollTimer?.cancel();
          phase = RuntimePhase.error;
          errorMessage = (event['message'] ?? 'Unknown worker error').toString();
          statusMessage = 'Worker error';
          _addBootLog('ERROR: $errorMessage');
          notifyListeners();
        } else if (ev == 'stopped') {
          _handleDisconnected('Auto-stopped (${event['reason'] ?? 'idle'}).');
        }
      },
      onError: (err) {
        if (!phase.isBusy) return;
        _addBootLog('Reconnecting beacon stream...');
        Future.delayed(const Duration(seconds: 3), () {
          if (phase.isBusy && _activeBeaconTopic == topic && _lastLaunchTime != null) {
            _listenToBeacon(topic, sessionToken, _lastLaunchTime!);
          }
        });
      },
      onDone: () {
        if (!phase.isBusy) return;
        Future.delayed(const Duration(seconds: 2), () {
          if (phase.isBusy && _activeBeaconTopic == topic && _lastLaunchTime != null) {
            _listenToBeacon(topic, sessionToken, _lastLaunchTime!);
          }
        });
      },
    );
  }

  /// Auto-creates/updates the private Kaggle GPU script & starts the agent runtime.
  Future<void> wakeAgent() async {
    final creds = credentials;
    if (creds == null) {
      errorMessage = 'Bind your Kaggle account first.';
      phase = RuntimePhase.error;
      notifyListeners();
      return;
    }

    final preset = settings.activePreset;
    if (preset.repoId.isEmpty || preset.filename.isEmpty) {
      errorMessage = 'Set a valid Hugging Face repo & GGUF filename in Runtime settings.';
      phase = RuntimePhase.error;
      notifyListeners();
      return;
    }

    _stopTimers();
    _beaconSub?.cancel();
    bootLogs.clear();
    bootElapsedSec = 0;
    errorMessage = null;
    phase = RuntimePhase.pushingKernel;
    statusMessage = 'Pushing worker to ${creds.username}/${settings.kernelSlug}...';
    _addBootLog(statusMessage);
    notifyListeners();

    _bootTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      bootElapsedSec++;
      notifyListeners();
    });

    final sessionToken = 'ug_${_randomToken(24)}';
    final beaconTopic = 'ugb_${_randomToken(18).toLowerCase()}';
    activeSessionToken = sessionToken;

    final hasCache = await _kaggle.datasetExists(creds, settings.cacheDatasetSlug);
    cacheDatasetReady = hasCache;
    final datasets = hasCache ? ['${creds.username}/${settings.cacheDatasetSlug}'] : <String>[];
    _addBootLog(hasCache
        ? 'Cache found: ${creds.username}/${settings.cacheDatasetSlug} (~45s boot)'
        : 'No cache dataset — will download GGUF via hf_transfer');

    final script = KaggleWorkerScript.buildAgentWorker(
      repoId: preset.repoId,
      filename: preset.filename,
      ctxLen: settings.ctxLen,
      idleStopSec: settings.idleStopSec,
      maxRuntimeSec: settings.maxRuntimeHours * 3600,
      sessionToken: sessionToken,
      beaconTopic: beaconTopic,
      systemPrompt: settings.systemPrompt,
    );

    final launchTime = DateTime.now();

    try {
      await _kaggle.pushScriptKernel(
        creds: creds,
        slug: settings.kernelSlug,
        title: 'UnGravity Agent',
        code: script,
        enableGpu: true,
        enableInternet: true,
        isPrivate: true,
        sessionTimeoutSeconds: settings.maxRuntimeHours * 3600,
        datasetDataSources: datasets,
      );
      phase = RuntimePhase.queued;
      statusMessage = 'Waiting for Kaggle GPU T4 × 2...';
      _addBootLog('Kernel pushed. Waiting for GPU allocation...');
      notifyListeners();
    } catch (e) {
      _bootTimer?.cancel();
      phase = RuntimePhase.error;
      errorMessage = e.toString();
      statusMessage = 'Push failed';
      _addBootLog('ERROR: $e');
      notifyListeners();
      return;
    }

    _listenToBeacon(beaconTopic, sessionToken, launchTime);

    _statusPollTimer = Timer.periodic(const Duration(seconds: 7), (_) async {
      if (!phase.isBusy) {
        _statusPollTimer?.cancel();
        return;
      }
      final st = await _kaggle.getKernelStatus(creds, settings.kernelSlug);
      if (st.status == 'queued' && phase == RuntimePhase.pushingKernel) {
        phase = RuntimePhase.queued;
        statusMessage = 'Queued on Kaggle T4 × 2...';
        notifyListeners();
      } else if (st.status == 'running' && phase == RuntimePhase.queued) {
        phase = RuntimePhase.bootingVm;
        statusMessage = 'GPU allocated — installing runtime...';
        _addBootLog('Kaggle status: RUNNING');
        notifyListeners();
      } else if (st.status == 'error' || st.status == 'cancel_acknowledged') {
        _bootTimer?.cancel();
        _statusPollTimer?.cancel();
        _beaconSub?.cancel();
        phase = RuntimePhase.error;
        errorMessage = st.failureMessage.isNotEmpty
            ? st.failureMessage
            : 'Kaggle kernel stopped (${st.status}).';
        statusMessage = 'Kernel stopped';
        _addBootLog('Kaggle status: ${st.status} ${st.failureMessage}');
        notifyListeners();
      }
    });
  }

  Future<bool> _connectToTunnel(String url, String token, {bool silent = false}) async {
    final client = AgentClient(baseUrl: url, sessionToken: token);
    try {
      final health = await client.fetchHealth();
      _agent = client;
      activeTunnelUrl = url;
      activeSessionToken = token;
      telemetry = health;
      phase = RuntimePhase.live;
      statusMessage = '${health.engine} · ${health.cached ? "Cached" : "Live"}';
      errorMessage = null;
      _bootTimer?.cancel();
      _statusPollTimer?.cancel();
      await _tryPersistActiveConnection();
      _startLiveTimers();
      notifyListeners();
      unawaited(loadFiles('.'));
      return true;
    } catch (e) {
      if (!silent) {
        errorMessage = 'Could not reach tunnel: $e';
        phase = RuntimePhase.error;
        notifyListeners();
      }
      return false;
    }
  }

  Future<bool> connectManual(String url, String token) async {
    if (url.trim().isEmpty || token.trim().isEmpty) return false;
    phase = RuntimePhase.openingTunnel;
    statusMessage = 'Connecting...';
    notifyListeners();
    return _connectToTunnel(url.trim(), token.trim());
  }

  Future<void> stopAgent() async {
    final client = _agent;
    phase = RuntimePhase.stopping;
    statusMessage = isGenerating
        ? 'Finishing current response before stopping...'
        : 'Shutting down GPU...';
    notifyListeners();
    if (client != null) {
      try {
        await client.requestShutdown();
      } catch (_) {}
    }
    if (!isGenerating) {
      _handleDisconnected('Stopped.');
    }
  }

  void _handleDisconnected(String msg) {
    _stopTimers();
    _beaconSub?.cancel();
    _activeBeaconTopic = null;
    _agent = null;
    activeTunnelUrl = null;
    activeSessionToken = null;
    telemetry = null;
    isGenerating = false;
    phase = RuntimePhase.offline;
    statusMessage = msg;
    unawaited(_tryPersistActiveConnection());
    unawaited(refreshAccountMeta());
    notifyListeners();
  }

  void _startLiveTimers() {
    _heartbeatTimer?.cancel();
    _healthTimer?.cancel();

    _heartbeatTimer = Timer.periodic(const Duration(seconds: 12), (_) async {
      if (!_appInForeground || _agent == null) return;
      try {
        await _agent!.sendHeartbeat();
      } catch (_) {}
    });

    _healthTimer = Timer.periodic(const Duration(seconds: 6), (_) async {
      if (!_appInForeground || _agent == null) return;
      try {
        telemetry = await _agent!.fetchHealth();
        notifyListeners();
      } catch (_) {
        if (phase == RuntimePhase.live && !isGenerating) {
          _handleDisconnected('Session ended.');
        }
      }
    });
  }

  void _stopTimers() {
    _heartbeatTimer?.cancel();
    _healthTimer?.cancel();
    _statusPollTimer?.cancel();
    _bootTimer?.cancel();
  }

  void onLifecycleChanged(bool isForeground) {
    _appInForeground = isForeground;
    if (!isForeground) {
      if (settings.autoStopOnLeave) {
        _heartbeatTimer?.cancel();
        _healthTimer?.cancel();
      }
    } else {
      if (_agent != null && phase == RuntimePhase.live) {
        unawaited(_agent!.sendHeartbeat().catchError((_) {}));
        _startLiveTimers();
      }
    }
  }

  Future<void> buildModelCacheDataset() async {
    final creds = credentials;
    if (creds == null) return;
    final preset = settings.activePreset;
    if (preset.repoId.isEmpty || preset.filename.isEmpty) {
      cacheStatusText = 'Select a valid model first.';
      notifyListeners();
      return;
    }

    cacheBuilding = true;
    cacheStatusText = 'Pushing CPU cache builder (0 GPU hrs)...';
    notifyListeners();

    final token = 'ugc_${_randomToken(18)}';
    final topic = 'ugcb_${_randomToken(16).toLowerCase()}';
    final since = DateTime.now();

    final code = KaggleWorkerScript.buildCacheDatasetScript(
      username: creds.username,
      datasetSlug: settings.cacheDatasetSlug,
      kaggleSecret: creds.secret,
      isBearerToken: creds.mode == KaggleAuthMode.bearerToken,
      repoId: preset.repoId,
      filename: preset.filename,
      beaconTopic: topic,
      sessionToken: token,
    );

    try {
      await _kaggle.pushScriptKernel(
        creds: creds,
        slug: 'ungravity-cache-builder',
        title: 'UnGravity Model Cache Builder',
        code: code,
        enableGpu: false,
        enableInternet: true,
        isPrivate: true,
      );
      _cacheBeaconSub?.cancel();
      _cacheBeaconSub = _kaggle
          .watchBeacons(topic: topic, sessionToken: token, since: since)
          .listen((ev) {
        final type = (ev['event'] ?? '').toString();
        final msg = (ev['message'] ?? '').toString();
        cacheStatusText = msg;
        if (type == 'cache_ready') {
          cacheBuilding = false;
          cacheDatasetReady = true;
          _cacheBeaconSub?.cancel();
        } else if (type == 'cache_error') {
          cacheBuilding = false;
          _cacheBeaconSub?.cancel();
        }
        notifyListeners();
      });
    } catch (e) {
      cacheBuilding = false;
      cacheStatusText = 'Cache push failed: $e';
      notifyListeners();
    }
  }

  Future<void> sendPrompt(String prompt) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty || _agent == null || isGenerating) return;

    final sess = activeSession;
    if (sess.messages.isEmpty) {
      sess.title = trimmed.length > 34 ? '${trimmed.substring(0, 34)}…' : trimmed;
    }
    sess.updatedAt = DateTime.now();

    sess.messages.add(AgentMessage(
      id: 'u_${DateTime.now().microsecondsSinceEpoch}',
      role: MessageRole.user,
      content: trimmed,
    ));

    final aiMsg = AgentMessage(
      id: 'a_${DateTime.now().microsecondsSinceEpoch}',
      role: MessageRole.assistant,
      content: '',
      streaming: true,
    );
    sess.messages.add(aiMsg);
    isGenerating = true;
    notifyListeners();
    unawaited(_persistSessions());

    final historyPayload = sess.messages
        .where((m) => m != aiMsg && m.error == null)
        .map((m) => {
              'role': m.role == MessageRole.user ? 'user' : 'assistant',
              'content': m.content,
            })
        .toList();

    _agentSub?.cancel();
    _agentSub = _agent!
        .streamAgent(
          messages: historyPayload,
          systemPrompt: settings.systemPrompt,
        )
        .listen(
      (event) {
        final type = (event['type'] ?? '').toString();
        if (type == 'assistant_delta') {
          aiMsg.content += (event['text'] ?? '').toString();
        } else if (type == 'tool_call') {
          aiMsg.tools.add(ToolEvent(
            id: (event['id'] ?? '').toString(),
            name: (event['name'] ?? '').toString(),
            args: Map<String, dynamic>.from((event['args'] as Map?) ?? {}),
          ));
        } else if (type == 'tool_result') {
          final id = (event['id'] ?? '').toString();
          final found = aiMsg.tools.cast<ToolEvent?>().firstWhere(
                (t) => t?.id == id,
                orElse: () => null,
              );
          if (found != null) {
            found.output = (event['output'] ?? '').toString();
            found.status = event['ok'] == true ? ToolStatus.done : ToolStatus.failed;
            found.durationMs = (event['duration_ms'] is num) ? (event['duration_ms'] as num).toInt() : 0;
            found.linesAdded = (event['added'] is num) ? (event['added'] as num).toInt() : 0;
            found.linesRemoved = (event['removed'] is num) ? (event['removed'] as num).toInt() : 0;
          }
          if (found != null && (found.name == 'write_file' || found.name == 'patch_file')) {
            unawaited(loadFiles(currentDir));
          }
        } else if (type == 'error') {
          aiMsg.error = (event['message'] ?? 'Agent error').toString();
        } else if (type == 'done') {
          aiMsg.streaming = false;
          isGenerating = false;
          unawaited(_persistSessions());
          if (phase == RuntimePhase.stopping) {
            _handleDisconnected('Stopped after finishing response.');
            return;
          }
        }
        notifyListeners();
      },
      onError: (e) {
        aiMsg.error = e.toString();
        aiMsg.streaming = false;
        isGenerating = false;
        unawaited(_persistSessions());
        if (phase == RuntimePhase.stopping) {
          _handleDisconnected('Stopped.');
          return;
        }
        notifyListeners();
      },
      onDone: () {
        aiMsg.streaming = false;
        isGenerating = false;
        unawaited(_persistSessions());
        if (phase == RuntimePhase.stopping) {
          _handleDisconnected('Stopped after finishing response.');
          return;
        }
        notifyListeners();
      },
    );
  }

  Future<void> stopGeneration() async {
    try {
      await _agent?.stopGeneration();
    } catch (_) {}
    _agentSub?.cancel();
    if (messages.isNotEmpty) messages.last.streaming = false;
    isGenerating = false;
    notifyListeners();
    unawaited(_persistSessions());
  }

  void clearChat() {
    activeSession.messages.clear();
    activeSession.title = 'New session';
    notifyListeners();
    unawaited(_persistSessions());
  }

  Future<void> loadFiles(String dir) async {
    if (_agent == null) return;
    filesLoading = true;
    currentDir = dir;
    notifyListeners();
    try {
      files = await _agent!.listFiles(dir);
    } catch (_) {}
    filesLoading = false;
    notifyListeners();
  }

  Future<String?> openFile(String path) async {
    if (_agent == null) return 'Agent offline';
    try {
      final text = await _agent!.readFile(path);
      openedFilePath = path;
      openedFileContent = text;
      notifyListeners();
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  void closeFile() {
    openedFilePath = null;
    openedFileContent = '';
    notifyListeners();
  }

  Future<String?> saveFile(String path, String content) async {
    if (_agent == null) return 'Agent offline';
    fileSaving = true;
    notifyListeners();
    try {
      await _agent!.writeFile(path, content);
      openedFilePath = path;
      openedFileContent = content;
      await loadFiles(currentDir);
      return null;
    } catch (e) {
      return e.toString();
    } finally {
      fileSaving = false;
      notifyListeners();
    }
  }

  Future<void> deleteFile(String path) async {
    if (_agent == null) return;
    await _agent!.deleteFile(path);
    if (openedFilePath == path) closeFile();
    await loadFiles(currentDir);
  }

  Future<void> runShell(String command) async {
    if (_agent == null || command.trim().isEmpty || terminalRunning) return;
    terminalRunning = true;
    notifyListeners();
    try {
      final entry = await _agent!.runTerminal(command.trim());
      terminalHistory.add(entry);
    } catch (e) {
      terminalHistory.add(TerminalEntry(
        command: command.trim(),
        output: e.toString(),
        exitCode: -1,
        durationMs: 0,
        timestamp: DateTime.now(),
      ));
    }
    terminalRunning = false;
    notifyListeners();
  }

  void clearTerminal() {
    terminalHistory.clear();
    notifyListeners();
  }

  String previewWorkerScript() {
    final p = settings.activePreset;
    return KaggleWorkerScript.buildAgentWorker(
      repoId: p.repoId.isEmpty ? 'REPO_ID' : p.repoId,
      filename: p.filename.isEmpty ? 'MODEL.gguf' : p.filename,
      ctxLen: settings.ctxLen,
      idleStopSec: settings.idleStopSec,
      maxRuntimeSec: settings.maxRuntimeHours * 3600,
      sessionToken: activeSessionToken ?? '<generated-per-session>',
      beaconTopic: '<private-random-topic>',
      systemPrompt: settings.systemPrompt,
    );
  }

  @override
  void dispose() {
    _stopTimers();
    _beaconSub?.cancel();
    _cacheBeaconSub?.cancel();
    _agentSub?.cancel();
    super.dispose();
  }
}
