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
  static const _kBootJobKey = 'ungravity_boot_job';
  static const _kCacheJobKey = 'ungravity_cache_job';
  static const _kKernelIdsKey = 'ungravity_kernel_ids';
  static const _kExtApiKeyKey = 'ungravity_ext_api_key';

  final FlutterSecureStorage _secure = const FlutterSecureStorage();
  final KaggleApi _kaggle = KaggleApi();

  bool initialized = false;
  KaggleCredentials? credentials;
  AppSettings settings = const AppSettings();
  String externalApiKey = '';
  QuotaInfo? quota;
  bool cacheDatasetReady = false;

  int? _agentKernelId;
  int? _cacheKernelId;

  RuntimePhase phase = RuntimePhase.offline;
  String statusMessage = 'Ready to wake Kaggle T4 × 2';
  String? errorMessage;
  int bootElapsedSec = 0;
  double bootProgress = 0.0;
  final List<String> bootLogs = [];

  String? activeTunnelUrl;
  String? activeSessionToken;
  AgentClient? _agent;
  TelemetryData? telemetry;

  // Multi-session history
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

  // Workspace explorer
  String currentDir = '.';
  List<WorkspaceEntry> files = [];
  bool filesLoading = false;
  String? openedFilePath;
  String openedFileContent = '';
  bool fileSaving = false;

  // Terminal
  final List<TerminalEntry> terminalHistory = [];
  bool terminalRunning = false;

  // Cache builder (resumable!)
  bool cacheBuilding = false;
  double cacheProgress = 0.0;
  String cacheStatusText = '';
  String? cacheError;

  // Timers & streams
  Timer? _heartbeatTimer;
  Timer? _healthTimer;
  Timer? _statusPollTimer;
  Timer? _bootTimer;
  Timer? _cachePollTimer;
  StreamSubscription<Map<String, dynamic>>? _beaconSub;
  StreamSubscription<Map<String, dynamic>>? _cacheBeaconSub;
  StreamSubscription<Map<String, dynamic>>? _agentSub;

  String? _activeBeaconTopic;
  DateTime? _lastLaunchTime;
  String? _activeCacheTopic;
  DateTime? _cacheLaunchTime;
  bool _appInForeground = true;

  Future<void> saveExternalApiKey(String key) async {
    externalApiKey = key.trim();
    if (externalApiKey.isEmpty) {
      await _secure.delete(key: _kExtApiKeyKey);
    } else {
      await _secure.write(key: _kExtApiKeyKey, value: externalApiKey);
    }
    notifyListeners();
  }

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
      externalApiKey = (await _secure.read(key: _kExtApiKeyKey)) ?? '';
      final idsStr = prefs.getString(_kKernelIdsKey);
      if (idsStr != null && idsStr.isNotEmpty) {
        final m = jsonDecode(idsStr) as Map<String, dynamic>;
        _agentKernelId = m['agent'] is int ? m['agent'] as int : null;
        _cacheKernelId = m['cache'] is int ? m['cache'] as int : null;
      }
      final sessRaw = prefs.getString(_kSessionsKey);
      if (sessRaw != null && sessRaw.isNotEmpty) {
        final list = jsonDecode(sessRaw) as List<dynamic>;
        sessions
          ..clear()
          ..addAll(list.map((e) => ChatSession.fromJson(Map<String, dynamic>.from(e as Map))));
      }
      if (sessions.isEmpty) {
        sessions.add(ChatSession(id: 'c_${DateTime.now().microsecondsSinceEpoch}', title: 'New session'));
      }
      activeChatId = sessions.first.id;
    } catch (_) {
      if (sessions.isEmpty) {
        sessions.add(ChatSession(id: 'c_${DateTime.now().microsecondsSinceEpoch}', title: 'New session'));
        activeChatId = sessions.first.id;
      }
    }

    initialized = true;
    notifyListeners();

    if (credentials != null) {
      await refreshAccountMeta();
      // Resume any active cache build automatically
      unawaited(_tryResumeCacheJob());
      // Try reconnecting live tunnel first
      final reconnected = await _tryReconnectPreviousSession();
      if (!reconnected) {
        // Check if a Kaggle agent notebook is ALREADY queued/running so we resume it!
        final resumedBoot = await _tryResumeBootJob();
        if (!resumedBoot && settings.autoWakeOnOpen) {
          Future.delayed(const Duration(milliseconds: 350), () {
            if (_appInForeground && phase == RuntimePhase.offline) {
              wakeAgent();
            }
          });
        }
      }
    }
  }

  Future<void> _saveKernelIds() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kKernelIdsKey, jsonEncode({'agent': _agentKernelId, 'cache': _cacheKernelId}));
  }

  Future<void> _saveBootJob(String? topic, String? token, DateTime? launchTime) async {
    final prefs = await SharedPreferences.getInstance();
    if (topic == null || token == null || launchTime == null) {
      await prefs.remove(_kBootJobKey);
    } else {
      await prefs.setString(_kBootJobKey, jsonEncode({
        'topic': topic,
        'token': token,
        'since': launchTime.millisecondsSinceEpoch,
      }));
    }
  }

  Future<void> _saveCacheJob(String? topic, String? token, DateTime? launchTime) async {
    final prefs = await SharedPreferences.getInstance();
    if (topic == null || token == null || launchTime == null) {
      await prefs.remove(_kCacheJobKey);
    } else {
      await prefs.setString(_kCacheJobKey, jsonEncode({
        'topic': topic,
        'token': token,
        'since': launchTime.millisecondsSinceEpoch,
      }));
    }
  }

  Future<bool> _tryResumeBootJob() async {
    final creds = credentials;
    if (creds == null) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kBootJobKey);
      if (raw == null || raw.isEmpty) return false;
      final st = await _kaggle.getKernelStatus(creds, settings.kernelSlug);
      if (st.status != 'queued' && st.status != 'running') {
        await _saveBootJob(null, null, null);
        return false;
      }
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final topic = (j['topic'] ?? '').toString();
      final token = (j['token'] ?? '').toString();
      final since = DateTime.fromMillisecondsSinceEpoch((j['since'] as num).toInt());
      if (topic.isEmpty || token.isEmpty) return false;

      activeSessionToken = token;
      phase = st.status == 'running' ? RuntimePhase.bootingVm : RuntimePhase.queued;
      statusMessage = 'Resuming active Kaggle session (${st.status.toUpperCase()})…';
      bootProgress = st.status == 'running' ? 0.25 : 0.1;
      bootElapsedSec = DateTime.now().difference(since).inSeconds.clamp(0, 9999);
      _addBootLog(statusMessage);
      notifyListeners();

      _bootTimer?.cancel();
      _bootTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        bootElapsedSec++;
        notifyListeners();
      });
      _listenToBeacon(topic, token, since);
      _startBootStatusPoller(creds);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _tryResumeCacheJob() async {
    final creds = credentials;
    if (creds == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kCacheJobKey);
      if (raw == null || raw.isEmpty) return;
      final st = await _kaggle.getKernelStatus(creds, 'ungravity-cache-builder');
      if (st.status != 'queued' && st.status != 'running') {
        await _saveCacheJob(null, null, null);
        await refreshAccountMeta();
        return;
      }
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final topic = (j['topic'] ?? '').toString();
      final token = (j['token'] ?? '').toString();
      final since = DateTime.fromMillisecondsSinceEpoch((j['since'] as num).toInt());
      if (topic.isEmpty || token.isEmpty) return;
      cacheBuilding = true;
      cacheError = null;
      cacheStatusText = 'Resuming cache builder (${st.status.toUpperCase()})…';
      notifyListeners();
      _listenToCacheBeacon(topic, token, since);
      _startCacheStatusPoller(creds);
    } catch (_) {}
  }

  Future<void> _persistSessions() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final capped = sessions.take(30).map((s) => s.toJson()).toList();
      await prefs.setString(_kSessionsKey, jsonEncode(capped));
    } catch (_) {}
  }

  void newSession() {
    final fresh = ChatSession(id: 'c_${DateTime.now().microsecondsSinceEpoch}', title: 'New session');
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

  Future<bool> _tryReconnectPreviousSession({int maxAttempts = 2}) async {
    if (settings.manualTunnelUrl.trim().isNotEmpty && settings.manualSessionToken.trim().isNotEmpty) {
      return _connectToTunnel(
        settings.manualTunnelUrl.trim(),
        settings.manualSessionToken.trim(),
        silent: true,
        maxAttempts: maxAttempts,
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
      return await _connectToTunnel(url, token, silent: true, maxAttempts: maxAttempts);
    } catch (_) {
      return false;
    }
  }

  Future<void> saveSettings(AppSettings updated) async {
    final modelChanged = updated.activePreset.filename != settings.activePreset.filename;
    settings = updated;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSettingsKey, jsonEncode(settings.toJson()));
    if (modelChanged && credentials != null) {
      unawaited(refreshAccountMeta());
    }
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
    _cacheBeaconSub?.cancel();
    credentials = null;
    quota = null;
    cacheDatasetReady = false;
    _agentKernelId = null;
    _cacheKernelId = null;
    activeTunnelUrl = null;
    activeSessionToken = null;
    _agent = null;
    telemetry = null;
    phase = RuntimePhase.offline;
    statusMessage = 'Not bound';
    await _secure.delete(key: _kCredsKey);
    await _tryPersistActiveConnection();
    await _saveBootJob(null, null, null);
    await _saveCacheJob(null, null, null);
    await _saveKernelIds();
    notifyListeners();
  }

  Future<void> refreshAccountMeta() async {
    final creds = credentials;
    if (creds == null) return;
    final preset = settings.activePreset;
    final results = await Future.wait([
      _kaggle.fetchQuota(creds),
      _kaggle.datasetHasFile(
        creds,
        settings.cacheDatasetSlug,
        expectedFilename: preset.filename.isEmpty ? null : preset.filename,
      ),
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

  void _startBootStatusPoller(KaggleCredentials creds) {
    _statusPollTimer?.cancel();
    _statusPollTimer = Timer.periodic(const Duration(seconds: 7), (_) async {
      if (!phase.isBusy) {
        _statusPollTimer?.cancel();
        return;
      }
      final st = await _kaggle.getKernelStatus(creds, settings.kernelSlug);
      if (st.status == 'queued' && phase == RuntimePhase.pushingKernel) {
        phase = RuntimePhase.queued;
        statusMessage = 'Queued on Kaggle T4 × 2…';
        notifyListeners();
      } else if (st.status == 'running' && phase == RuntimePhase.queued) {
        phase = RuntimePhase.bootingVm;
        statusMessage = 'GPU allocated — installing runtime…';
        if (bootProgress < 0.15) bootProgress = 0.15;
        _addBootLog('Kaggle status: RUNNING');
        notifyListeners();
      } else if (st.status == 'error' || st.status == 'cancel_acknowledged') {
        _bootTimer?.cancel();
        _statusPollTimer?.cancel();
        _beaconSub?.cancel();
        await _saveBootJob(null, null, null);
        phase = RuntimePhase.error;
        errorMessage = st.failureMessage.isNotEmpty
            ? st.failureMessage
            : 'Kaggle kernel stopped (${st.status}). Tap Retry to resume.';
        statusMessage = 'Kernel stopped';
        _addBootLog('Kaggle status: ${st.status} ${st.failureMessage}');
        notifyListeners();
      }
    });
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
        if (event['progress'] is num) {
          bootProgress = (event['progress'] as num).toDouble().clamp(0.0, 1.0);
        }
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
            bootProgress = 1.0;
            _addBootLog('Tunnel ready (${event['engine'] ?? 'llm'})');
            await _connectToTunnel(url, sessionToken);
          }
        } else if (ev == 'error') {
          _bootTimer?.cancel();
          _statusPollTimer?.cancel();
          await _saveBootJob(null, null, null);
          phase = RuntimePhase.error;
          errorMessage = (event['message'] ?? 'Unknown worker error').toString();
          statusMessage = 'Worker error';
          _addBootLog('ERROR: $errorMessage');
          notifyListeners();
        } else if (ev == 'stopped') {
          await _saveBootJob(null, null, null);
          _handleDisconnected('Auto-stopped (${event['reason'] ?? 'idle'}).');
        }
      },
      onError: (_) {
        if (!phase.isBusy) return;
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

  /// Auto-creates OR updates the SAME private Kaggle GPU notebook & resumes if already running.
  Future<void> wakeAgent({bool forceRestart = false}) async {
    final creds = credentials;
    if (creds == null) {
      errorMessage = 'Bind your Kaggle account first.';
      phase = RuntimePhase.error;
      notifyListeners();
      return;
    }

    final preset = settings.activePreset;
    if (preset.repoId.isEmpty || preset.filename.isEmpty) {
      errorMessage = 'Set a valid Hugging Face repo & GGUF filename in Settings.';
      phase = RuntimePhase.error;
      notifyListeners();
      return;
    }

    // If a live tunnel URL was already received from the running notebook, try reconnecting FIRST
    // instead of losing a loaded Dual-T4 GPU session to a brief DNS propagation lag!
    if (!forceRestart) {
      final reconnected = await _tryReconnectPreviousSession(maxAttempts: 3);
      if (reconnected) return;
      final resumed = await _tryResumeBootJob();
      if (resumed) return;
    }

    _stopTimers();
    _beaconSub?.cancel();
    bootLogs.clear();
    bootElapsedSec = 0;
    bootProgress = 0.05;
    errorMessage = null;
    phase = RuntimePhase.pushingKernel;
    statusMessage = 'Updating ${creds.username}/${settings.kernelSlug}…';
    _addBootLog(statusMessage);
    notifyListeners();

    _bootTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      bootElapsedSec++;
      notifyListeners();
    });

    final sessionToken = 'ug_${_randomToken(24)}';
    final beaconTopic = 'ugb_${_randomToken(18).toLowerCase()}';
    activeSessionToken = sessionToken;

    final hasCache = await _kaggle.datasetHasFile(
      creds,
      settings.cacheDatasetSlug,
      expectedFilename: preset.filename,
    );
    cacheDatasetReady = hasCache;
    final datasets = hasCache ? ['${creds.username}/${settings.cacheDatasetSlug}'] : <String>[];
    _addBootLog(hasCache
        ? 'Verified cached ${preset.filename} in ${settings.cacheDatasetSlug} (~45s boot)'
        : 'Cache missing — worker will download via resumable hf_transfer/curl');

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
      final res = await _kaggle.pushScriptKernel(
        creds: creds,
        slug: settings.kernelSlug,
        title: 'UnGravity Agent',
        code: script,
        enableGpu: true,
        existingKernelId: _agentKernelId,
        enableInternet: true,
        isPrivate: true,
        sessionTimeoutSeconds: settings.maxRuntimeHours * 3600,
        datasetDataSources: datasets,
      );
      if (res['kernelId'] is int) {
        _agentKernelId = res['kernelId'] as int;
        await _saveKernelIds();
      }
      await _saveBootJob(beaconTopic, sessionToken, launchTime);
      phase = RuntimePhase.queued;
      bootProgress = 0.08;
      statusMessage = 'Waiting for Kaggle GPU T4 × 2…';
      _addBootLog('Updated same notebook (v${res['versionNumber'] ?? 'latest'}). Waiting for GPU…');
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
    _startBootStatusPoller(creds);
  }

  Future<bool> _connectToTunnel(
    String url,
    String token, {
    bool silent = false,
    int maxAttempts = 12,
  }) async {
    // Persist the tunnel immediately so Resume/app restart can retry IT without losing the GPU!
    activeTunnelUrl = url;
    activeSessionToken = token;
    unawaited(_tryPersistActiveConnection());

    if (!silent) {
      phase = RuntimePhase.openingTunnel;
      bootProgress = bootProgress < 0.96 ? 0.96 : bootProgress;
      notifyListeners();
    }

    final client = AgentClient(baseUrl: url, sessionToken: token);
    Object? lastErr;
    for (int attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        final health = await client.fetchHealth();
        _agent?.close();
        _agent = client;
        activeTunnelUrl = url;
        activeSessionToken = token;
        telemetry = health;
        phase = RuntimePhase.live;
        bootProgress = 1.0;
        statusMessage = '${health.engine} · ${health.cached ? "Cached" : "Live"}';
        errorMessage = null;
        _bootTimer?.cancel();
        _statusPollTimer?.cancel();
        await _tryPersistActiveConnection();
        await _saveBootJob(null, null, null);
        _startLiveTimers();
        notifyListeners();
        unawaited(loadFiles('.'));
        return true;
      } catch (e) {
        lastErr = e;
        if (attempt < maxAttempts) {
          final isDns = e.toString().contains('Failed host lookup') || e.toString().contains('SocketException');
          if (!silent) {
            statusMessage = isDns
                ? 'Resolving tunnel DNS ($attempt/$maxAttempts)…'
                : 'Connecting to tunnel ($attempt/$maxAttempts)…';
            _addBootLog(statusMessage);
            notifyListeners();
          }
          await Future.delayed(Duration(seconds: attempt < 5 ? 2 : 4));
        }
      }
    }

    client.close();
    if (!silent) {
      final errStr = lastErr.toString();
      errorMessage = errStr.contains('Failed host lookup')
          ? 'Tunnel DNS still unreachable after $maxAttempts attempts ($url). Tap Resume to retry connecting to the running GPU.'
          : 'Could not reach tunnel: $errStr';
      phase = RuntimePhase.error;
      _bootTimer?.cancel();
      notifyListeners();
    }
    return false;
  }

  Future<bool> connectManual(String url, String token) async {
    if (url.trim().isEmpty || token.trim().isEmpty) return false;
    phase = RuntimePhase.openingTunnel;
    statusMessage = 'Connecting…';
    notifyListeners();
    return _connectToTunnel(url.trim(), token.trim());
  }

  Future<void> stopAgent() async {
    final client = _agent;
    phase = RuntimePhase.stopping;
    statusMessage = isGenerating
        ? 'Finishing current response before stopping…'
        : 'Shutting down GPU…';
    notifyListeners();
    await _saveBootJob(null, null, null);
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
    _agent?.close();
    _agent = null;
    activeTunnelUrl = null;
    activeSessionToken = null;
    telemetry = null;
    isGenerating = false;
    bootProgress = 0.0;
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

  void _startCacheStatusPoller(KaggleCredentials creds) {
    _cachePollTimer?.cancel();
    _cachePollTimer = Timer.periodic(const Duration(seconds: 8), (_) async {
      if (!cacheBuilding) {
        _cachePollTimer?.cancel();
        return;
      }
      final st = await _kaggle.getKernelStatus(creds, 'ungravity-cache-builder');
      if (st.status == 'complete') {
        cacheBuilding = false;
        cacheProgress = 1.0;
        _cachePollTimer?.cancel();
        await _saveCacheJob(null, null, null);
        await refreshAccountMeta();
        cacheStatusText = cacheDatasetReady
            ? 'Cache ready (${settings.activePreset.name})'
            : 'Finished — tap Refresh to verify dataset';
        notifyListeners();
      } else if (st.status == 'error' || st.status == 'cancel_acknowledged') {
        cacheBuilding = false;
        _cachePollTimer?.cancel();
        await _saveCacheJob(null, null, null);
        cacheError = st.failureMessage.isNotEmpty
            ? st.failureMessage
            : 'Cache builder stopped (${st.status}). Tap Retry — it updates the SAME notebook.';
        cacheStatusText = 'Failed (tap Retry to resume)';
        notifyListeners();
      }
    });
  }

  void _listenToCacheBeacon(String topic, String token, DateTime since) {
    _cacheBeaconSub?.cancel();
    _activeCacheTopic = topic;
    _cacheLaunchTime = since;
    _cacheBeaconSub = _kaggle
        .watchBeacons(topic: topic, sessionToken: token, since: since)
        .listen(
      (ev) async {
        final type = (ev['event'] ?? '').toString();
        final msg = (ev['message'] ?? '').toString();
        if (ev['progress'] is num) {
          cacheProgress = (ev['progress'] as num).toDouble().clamp(0.0, 1.0);
        }
        cacheStatusText = msg;
        if (type == 'cache_ready') {
          cacheBuilding = false;
          cacheError = null;
          cacheProgress = 1.0;
          cacheDatasetReady = true;
          _cachePollTimer?.cancel();
          _cacheBeaconSub?.cancel();
          await _saveCacheJob(null, null, null);
        } else if (type == 'cache_error') {
          cacheBuilding = false;
          cacheError = msg;
          _cachePollTimer?.cancel();
          _cacheBeaconSub?.cancel();
          await _saveCacheJob(null, null, null);
        }
        notifyListeners();
      },
      onError: (_) {
        if (!cacheBuilding) return;
        Future.delayed(const Duration(seconds: 3), () {
          if (cacheBuilding && _activeCacheTopic == topic && _cacheLaunchTime != null) {
            _listenToCacheBeacon(topic, token, _cacheLaunchTime!);
          }
        });
      },
    );
  }

  /// One-tap resumable CPU cache builder (ALWAYS updates the SAME notebook via numeric kernelId!).
  Future<void> buildModelCacheDataset() async {
    final creds = credentials;
    if (creds == null) return;
    final preset = settings.activePreset;
    if (preset.repoId.isEmpty || preset.filename.isEmpty) {
      cacheError = 'Select a valid model first.';
      notifyListeners();
      return;
    }

    // If cache builder is ALREADY queued/running, resume listening instead of colliding!
    final existingStatus = await _kaggle.getKernelStatus(creds, 'ungravity-cache-builder');
    if (existingStatus.status == 'queued' || existingStatus.status == 'running') {
      await _tryResumeCacheJob();
      if (!cacheBuilding) {
        cacheBuilding = true;
        cacheError = null;
        cacheStatusText = 'Same cache notebook is already ${existingStatus.status.toUpperCase()} — tracking progress…';
        _startCacheStatusPoller(creds);
        notifyListeners();
      }
      return;
    }

    cacheBuilding = true;
    cacheError = null;
    cacheProgress = 0.05;
    cacheStatusText = 'Updating cache notebook (0 GPU hrs)…';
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
      final res = await _kaggle.pushScriptKernel(
        creds: creds,
        slug: 'ungravity-cache-builder',
        title: 'UnGravity Model Cache Builder',
        code: code,
        enableGpu: false,
        existingKernelId: _cacheKernelId,
        enableInternet: true,
        isPrivate: true,
      );
      if (res['kernelId'] is int) {
        _cacheKernelId = res['kernelId'] as int;
        await _saveKernelIds();
      }
      await _saveCacheJob(topic, token, since);
      cacheStatusText = 'Running v${res['versionNumber'] ?? 'latest'} on CPU (0 GPU hrs)…';
      notifyListeners();
      _listenToCacheBeacon(topic, token, since);
      _startCacheStatusPoller(creds);
    } catch (e) {
      cacheBuilding = false;
      cacheError = e.toString();
      cacheStatusText = 'Cache push failed';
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
        .map((m) => {'role': m.role == MessageRole.user ? 'user' : 'assistant', 'content': m.content})
        .toList();

    Map<String, String>? extLlm;
    if (settings.useExternalApi &&
        settings.externalApiBaseUrl.trim().isNotEmpty &&
        settings.externalApiModel.trim().isNotEmpty) {
      extLlm = {
        'base_url': settings.externalApiBaseUrl.trim(),
        'model': settings.externalApiModel.trim(),
        'api_key': externalApiKey.trim(),
      };
    }

    _agentSub?.cancel();
    _agentSub = _agent!
        .streamAgent(
      messages: historyPayload,
      systemPrompt: settings.systemPrompt,
      maxSteps: 30,
      externalLlm: extLlm,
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
          final found = aiMsg.tools.cast<ToolEvent?>().firstWhere((t) => t?.id == id, orElse: () => null);
          if (found != null) {
            found.output = (event['output'] ?? '').toString();
            found.status = event['ok'] == true ? ToolStatus.done : ToolStatus.failed;
            found.durationMs = (event['duration_ms'] is num) ? (event['duration_ms'] as num).toInt() : 0;
            found.linesAdded = (event['added'] is num) ? (event['added'] as num).toInt() : 0;
            found.linesRemoved = (event['removed'] is num) ? (event['removed'] as num).toInt() : 0;
            final img = event['image_b64']?.toString();
            if (img != null && img.isNotEmpty) found.imageBase64 = img;
          }
          if (found != null &&
              const {'write_file', 'patch_file', 'multi_patch', 'delete_path', 'move_path', 'download_file'}
                  .contains(found.name)) {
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
      terminalHistory.add(await _agent!.runTerminal(command.trim()));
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
    _cachePollTimer?.cancel();
    _beaconSub?.cancel();
    _cacheBeaconSub?.cancel();
    _agentSub?.cancel();
    super.dispose();
  }
}
