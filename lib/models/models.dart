import 'dart:convert';

enum KaggleAuthMode { bearerToken, legacyKey }

class KaggleCredentials {
  final String username;
  final String secret; // KGAT_... token OR legacy 32-char API key
  final KaggleAuthMode mode;

  const KaggleCredentials({
    required this.username,
    required this.secret,
    required this.mode,
  });

  Map<String, String> authHeaders() {
    if (mode == KaggleAuthMode.bearerToken) {
      return {'Authorization': 'Bearer $secret'};
    }
    final basic = base64Encode(utf8.encode('$username:$secret'));
    return {'Authorization': 'Basic $basic'};
  }

  Map<String, dynamic> toJson() => {
        'username': username,
        'secret': secret,
        'mode': mode.name,
      };

  factory KaggleCredentials.fromJson(Map<String, dynamic> j) =>
      KaggleCredentials(
        username: (j['username'] ?? '').toString(),
        secret: (j['secret'] ?? '').toString(),
        mode: j['mode'] == KaggleAuthMode.legacyKey.name
            ? KaggleAuthMode.legacyKey
            : KaggleAuthMode.bearerToken,
      );
}

class ModelPreset {
  final String id;
  final String name;
  final String subtitle;
  final String repoId;
  final String filename;
  final String sizeLabel;
  final String tag;

  const ModelPreset({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.repoId,
    required this.filename,
    required this.sizeLabel,
    required this.tag,
  });

  static const List<ModelPreset> defaults = [
    ModelPreset(
      id: 'qwen3-coder-30b-a3b',
      name: 'Qwen3-Coder 30B-A3B',
      subtitle: 'Abliterated · MoE (3B active) · Best free T4×2',
      repoId: 'mradermacher/Huihui-Qwen3-Coder-30B-A3B-Instruct-abliterated-GGUF',
      filename: 'Huihui-Qwen3-Coder-30B-A3B-Instruct-abliterated.Q4_K_M.gguf',
      sizeLabel: '18.6 GB',
      tag: 'Recommended',
    ),
    ModelPreset(
      id: 'deepseek-v41-flash-9b-distill',
      name: 'DeepSeek V4.1-Flash Distill 9B',
      subtitle: 'Abliterated · Ultra-fast T4×2 · Great for browsing',
      repoId: 'mradermacher/DeepSeek-V4.1-Flash-1017-Distill-Qwen-9B-Abliterated-i1-GGUF',
      filename: 'DeepSeek-V4.1-Flash-1017-Distill-Qwen-9B-Abliterated.i1-Q4_K_M.gguf',
      sizeLabel: '6.0 GB',
      tag: 'DeepSeek',
    ),
    ModelPreset(
      id: 'deepseek-r1-32b',
      name: 'DeepSeek R1-Distill 32B',
      subtitle: 'Abliterated · Heavy reasoning & coding on T4×2',
      repoId: 'bartowski/DeepSeek-R1-Distill-Qwen-32B-abliterated-GGUF',
      filename: 'DeepSeek-R1-Distill-Qwen-32B-abliterated-Q4_K_M.gguf',
      sizeLabel: '19.9 GB',
      tag: 'DeepSeek',
    ),
    ModelPreset(
      id: 'qwen38-27b',
      name: 'Qwen3.8 27B',
      subtitle: 'Abliterated · Dense 27B · Strong reasoning',
      repoId: 'huihui-ai/Huihui-Qwen3.8-27B-abliterated-GGUF',
      filename: 'Huihui-Qwen3.8-27B-abliterated-UD-DW-Q4_K_M.gguf',
      sizeLabel: '16.6 GB',
      tag: 'Dense',
    ),
    ModelPreset(
      id: 'custom',
      name: 'Custom Hugging Face GGUF',
      subtitle: 'Specify any HF repo & .gguf file',
      repoId: '',
      filename: '',
      sizeLabel: 'Custom',
      tag: 'Custom',
    ),
  ];
}

class QuotaInfo {
  final double gpuUsedHours;
  final double gpuTotalHours;
  final double tpuUsedHours;
  final double tpuTotalHours;
  final DateTime? refreshTime;

  const QuotaInfo({
    required this.gpuUsedHours,
    required this.gpuTotalHours,
    this.tpuUsedHours = 0,
    this.tpuTotalHours = 0,
    this.refreshTime,
  });

  double get gpuRemaining =>
      (gpuTotalHours - gpuUsedHours).clamp(0.0, gpuTotalHours);
}

enum RuntimePhase {
  offline,
  pushingKernel,
  queued,
  bootingVm,
  loadingModel,
  openingTunnel,
  live,
  stopping,
  error,
}

extension RuntimePhaseX on RuntimePhase {
  String get label {
    switch (this) {
      case RuntimePhase.offline:
        return 'Offline';
      case RuntimePhase.pushingKernel:
        return 'Pushing Kernel';
      case RuntimePhase.queued:
        return 'In GPU Queue';
      case RuntimePhase.bootingVm:
        return 'Booting T4 × 2';
      case RuntimePhase.loadingModel:
        return 'Loading Model';
      case RuntimePhase.openingTunnel:
        return 'Opening Tunnel';
      case RuntimePhase.live:
        return 'Live · T4 × 2';
      case RuntimePhase.stopping:
        return 'Stopping';
      case RuntimePhase.error:
        return 'Error';
    }
  }

  bool get isBusy =>
      this == RuntimePhase.pushingKernel ||
      this == RuntimePhase.queued ||
      this == RuntimePhase.bootingVm ||
      this == RuntimePhase.loadingModel ||
      this == RuntimePhase.openingTunnel;

  int get stageIndex {
    switch (this) {
      case RuntimePhase.pushingKernel:
        return 0;
      case RuntimePhase.queued:
      case RuntimePhase.bootingVm:
        return 1;
      case RuntimePhase.loadingModel:
        return 2;
      case RuntimePhase.openingTunnel:
        return 3;
      case RuntimePhase.live:
        return 4;
      default:
        return -1;
    }
  }
}

enum ToolStatus { running, done, failed }

class ToolEvent {
  final String id;
  final String name;
  final Map<String, dynamic> args;
  String output;
  ToolStatus status;
  int durationMs;
  int linesAdded;
  int linesRemoved;
  String? imageBase64;

  ToolEvent({
    required this.id,
    required this.name,
    required this.args,
    this.output = '',
    this.status = ToolStatus.running,
    this.durationMs = 0,
    this.linesAdded = 0,
    this.linesRemoved = 0,
    this.imageBase64,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'args': args,
        'output': output,
        'status': status.name,
        'durationMs': durationMs,
        'linesAdded': linesAdded,
        'linesRemoved': linesRemoved,
        if (imageBase64 != null) 'imageBase64': imageBase64,
      };

  factory ToolEvent.fromJson(Map<String, dynamic> j) => ToolEvent(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        args: Map<String, dynamic>.from((j['args'] as Map?) ?? {}),
        output: (j['output'] ?? '').toString(),
        status: ToolStatus.values.firstWhere(
          (s) => s.name == j['status'],
          orElse: () => ToolStatus.done,
        ),
        durationMs: (j['durationMs'] is num) ? (j['durationMs'] as num).toInt() : 0,
        linesAdded: (j['linesAdded'] is num) ? (j['linesAdded'] as num).toInt() : 0,
        linesRemoved: (j['linesRemoved'] is num) ? (j['linesRemoved'] as num).toInt() : 0,
        imageBase64: j['imageBase64']?.toString(),
      );

  String get summary {
    if (name == 'run_command' || name == 'start_process') {
      return (args['command'] ?? '').toString();
    }
    if (args.containsKey('url')) return (args['url'] ?? '').toString();
    if (args.containsKey('path')) return (args['path'] ?? '').toString();
    if (args.containsKey('pattern')) return (args['pattern'] ?? '').toString();
    if (args.containsKey('query')) return '"${args['query']}"';
    if (args.containsKey('ref')) return '[${args['ref']}] ${args['text'] ?? ''}';
    if (args.containsKey('selector')) return (args['selector'] ?? '').toString();
    if (args.containsKey('message')) return (args['message'] ?? '').toString();
    if (args.containsKey('pid')) return 'pid ${args['pid']}';
    if (args.containsKey('direction')) return (args['direction'] ?? '').toString();
    if (args.containsKey('key')) return (args['key'] ?? '').toString();
    if (args.containsKey('code')) {
      final s = (args['code'] ?? '').toString().replaceAll('\n', ' ');
      return s.length > 60 ? '${s.substring(0, 60)}…' : s;
    }
    return args.isEmpty ? '' : jsonEncode(args);
  }
}

enum MessageRole { user, assistant }

class AgentMessage {
  final String id;
  final MessageRole role;
  String content;
  final List<ToolEvent> tools;
  final DateTime timestamp;
  bool streaming;
  String? error;

  AgentMessage({
    required this.id,
    required this.role,
    required this.content,
    List<ToolEvent>? tools,
    DateTime? timestamp,
    this.streaming = false,
    this.error,
  })  : tools = tools ?? [],
        timestamp = timestamp ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role.name,
        'content': content,
        'tools': tools.map((t) => t.toJson()).toList(),
        'timestamp': timestamp.toIso8601String(),
        'error': error,
      };

  factory AgentMessage.fromJson(Map<String, dynamic> j) => AgentMessage(
        id: (j['id'] ?? '').toString(),
        role: j['role'] == MessageRole.user.name ? MessageRole.user : MessageRole.assistant,
        content: (j['content'] ?? '').toString(),
        tools: (j['tools'] as List<dynamic>? ?? [])
            .map((e) => ToolEvent.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        timestamp: DateTime.tryParse((j['timestamp'] ?? '').toString()) ?? DateTime.now(),
        error: j['error']?.toString(),
      );
}

class ChatSession {
  final String id;
  String title;
  final String project;
  DateTime updatedAt;
  final List<AgentMessage> messages;

  ChatSession({
    required this.id,
    required this.title,
    this.project = 'Kaggle T4×2',
    DateTime? updatedAt,
    List<AgentMessage>? messages,
  })  : updatedAt = updatedAt ?? DateTime.now(),
        messages = messages ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'project': project,
        'updatedAt': updatedAt.toIso8601String(),
        'messages': messages.map((m) => m.toJson()).toList(),
      };

  factory ChatSession.fromJson(Map<String, dynamic> j) => ChatSession(
        id: (j['id'] ?? '').toString(),
        title: (j['title'] ?? 'New Conversation').toString(),
        project: (j['project'] ?? 'Kaggle T4×2').toString(),
        updatedAt: DateTime.tryParse((j['updatedAt'] ?? '').toString()) ?? DateTime.now(),
        messages: (j['messages'] as List<dynamic>? ?? [])
            .map((e) => AgentMessage.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

class WorkspaceEntry {
  final String path;
  final String name;
  final bool isDir;
  final int size;

  const WorkspaceEntry({
    required this.path,
    required this.name,
    required this.isDir,
    required this.size,
  });

  factory WorkspaceEntry.fromJson(Map<String, dynamic> j) => WorkspaceEntry(
        path: (j['path'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        isDir: j['is_dir'] == true,
        size: (j['size'] is num) ? (j['size'] as num).toInt() : 0,
      );
}

class GpuMetric {
  final int index;
  final String name;
  final int memUsedMb;
  final int memTotalMb;
  final int utilPct;
  final int tempC;

  const GpuMetric({
    required this.index,
    required this.name,
    required this.memUsedMb,
    required this.memTotalMb,
    required this.utilPct,
    required this.tempC,
  });

  factory GpuMetric.fromJson(Map<String, dynamic> j) => GpuMetric(
        index: (j['index'] is num) ? (j['index'] as num).toInt() : 0,
        name: (j['name'] ?? 'Tesla T4').toString(),
        memUsedMb: (j['mem_used_mb'] is num) ? (j['mem_used_mb'] as num).toInt() : 0,
        memTotalMb: (j['mem_total_mb'] is num) ? (j['mem_total_mb'] as num).toInt() : 15360,
        utilPct: (j['util_pct'] is num) ? (j['util_pct'] as num).toInt() : 0,
        tempC: (j['temp_c'] is num) ? (j['temp_c'] as num).toInt() : 0,
      );
}

class TelemetryData {
  final String model;
  final String engine;
  final int ctxLen;
  final bool cached;
  final int uptimeSec;
  final int idleSec;
  final int idleStopSec;
  final int busyCount;
  final String phase;
  final List<GpuMetric> gpus;

  const TelemetryData({
    required this.model,
    this.engine = 'llama-server',
    required this.ctxLen,
    required this.cached,
    required this.uptimeSec,
    required this.idleSec,
    required this.idleStopSec,
    required this.busyCount,
    required this.phase,
    required this.gpus,
  });

  factory TelemetryData.fromJson(Map<String, dynamic> j) => TelemetryData(
        model: (j['model'] ?? '').toString(),
        engine: (j['engine'] ?? 'llama-server').toString(),
        ctxLen: (j['ctx_len'] is num) ? (j['ctx_len'] as num).toInt() : 32768,
        cached: j['cached'] == true,
        uptimeSec: (j['uptime_sec'] is num) ? (j['uptime_sec'] as num).toInt() : 0,
        idleSec: (j['idle_sec'] is num) ? (j['idle_sec'] as num).toInt() : 0,
        idleStopSec: (j['idle_stop_sec'] is num) ? (j['idle_stop_sec'] as num).toInt() : 90,
        busyCount: (j['busy'] is num) ? (j['busy'] as num).toInt() : 0,
        phase: (j['phase'] ?? 'live').toString(),
        gpus: (j['gpus'] as List<dynamic>? ?? [])
            .map((e) => GpuMetric.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

class TerminalEntry {
  final String command;
  final String output;
  final int exitCode;
  final int durationMs;
  final DateTime timestamp;

  const TerminalEntry({
    required this.command,
    required this.output,
    required this.exitCode,
    required this.durationMs,
    required this.timestamp,
  });
}

class AppSettings {
  static const String defaultSystemPrompt =
      'You are UnGravity, an autonomous full-stack engineering and web-automation agent inside Linux (/kaggle/working/project). '
      'You have tools for files/code (list_files, read_file, write_file, patch_file, multi_patch, delete_path, move_path, find_files, search_text, file_info), '
      'shell & background servers (run_command, start_process, process_status, kill_process, python_exec, system_info), '
      'git (git_status, git_diff, git_commit, git_log), '
      'web & HTTP (web_search, fetch_url, http_request, download_file), '
      'a real headless Chromium browser via Playwright (browser_open, browser_click, browser_type, browser_press, browser_scroll, browser_select, browser_eval, browser_extract, browser_screenshot, browser_back, browser_close), '
      'planning & memory (todo_write, todo_read, memory_save, memory_search). '
      'When browsing, call browser_open first to get numbered [ref] IDs for every button/link/input, then click/type using those refs. '
      'Verify every code edit by running tests/commands and report concisely with clickable file names.';

  final String modelPresetId;
  final String customRepoId;
  final String customFilename;
  final int ctxLen;
  final bool autoWakeOnOpen;
  final bool autoStopOnLeave;
  final int idleStopSec;
  final int maxRuntimeHours;
  final String kernelSlug;
  final String cacheDatasetSlug;
  final String manualTunnelUrl;
  final String manualSessionToken;
  final bool useExternalApi;
  final String externalApiBaseUrl;
  final String externalApiModel;
  final String systemPrompt;

  const AppSettings({
    this.modelPresetId = 'qwen3-coder-30b-a3b',
    this.customRepoId = '',
    this.customFilename = '',
    this.ctxLen = 32768,
    this.autoWakeOnOpen = true,
    this.autoStopOnLeave = true,
    this.idleStopSec = 90,
    this.maxRuntimeHours = 3,
    this.kernelSlug = 'ungravity-agent',
    this.cacheDatasetSlug = 'ungravity-models',
    this.manualTunnelUrl = '',
    this.manualSessionToken = '',
    this.useExternalApi = false,
    this.externalApiBaseUrl = 'https://cloud-api.near.ai/v1',
    this.externalApiModel = 'deepseek-ai/DeepSeek-V4.1-Flash-1214-abliterated',
    this.systemPrompt = defaultSystemPrompt,
  });

  ModelPreset get activePreset {
    final base = ModelPreset.defaults.firstWhere(
      (p) => p.id == modelPresetId,
      orElse: () => ModelPreset.defaults.first,
    );
    if (base.id == 'custom') {
      return ModelPreset(
        id: 'custom',
        name: customFilename.isEmpty ? 'Custom GGUF' : customFilename.split('/').last,
        subtitle: customRepoId.isEmpty ? 'Configure in Settings' : customRepoId,
        repoId: customRepoId.trim(),
        filename: customFilename.trim(),
        sizeLabel: 'Custom',
        tag: 'Custom',
      );
    }
    return base;
  }

  String get activeModelDisplayName {
    if (useExternalApi && externalApiModel.trim().isNotEmpty) {
      return externalApiModel.trim().split('/').last;
    }
    return activePreset.name;
  }

  AppSettings copyWith({
    String? modelPresetId,
    String? customRepoId,
    String? customFilename,
    int? ctxLen,
    bool? autoWakeOnOpen,
    bool? autoStopOnLeave,
    int? idleStopSec,
    int? maxRuntimeHours,
    String? kernelSlug,
    String? cacheDatasetSlug,
    String? manualTunnelUrl,
    String? manualSessionToken,
    bool? useExternalApi,
    String? externalApiBaseUrl,
    String? externalApiModel,
    String? systemPrompt,
  }) =>
      AppSettings(
        modelPresetId: modelPresetId ?? this.modelPresetId,
        customRepoId: customRepoId ?? this.customRepoId,
        customFilename: customFilename ?? this.customFilename,
        ctxLen: ctxLen ?? this.ctxLen,
        autoWakeOnOpen: autoWakeOnOpen ?? this.autoWakeOnOpen,
        autoStopOnLeave: autoStopOnLeave ?? this.autoStopOnLeave,
        idleStopSec: idleStopSec ?? this.idleStopSec,
        maxRuntimeHours: maxRuntimeHours ?? this.maxRuntimeHours,
        kernelSlug: kernelSlug ?? this.kernelSlug,
        cacheDatasetSlug: cacheDatasetSlug ?? this.cacheDatasetSlug,
        manualTunnelUrl: manualTunnelUrl ?? this.manualTunnelUrl,
        manualSessionToken: manualSessionToken ?? this.manualSessionToken,
        useExternalApi: useExternalApi ?? this.useExternalApi,
        externalApiBaseUrl: externalApiBaseUrl ?? this.externalApiBaseUrl,
        externalApiModel: externalApiModel ?? this.externalApiModel,
        systemPrompt: systemPrompt ?? this.systemPrompt,
      );

  Map<String, dynamic> toJson() => {
        'modelPresetId': modelPresetId,
        'customRepoId': customRepoId,
        'customFilename': customFilename,
        'ctxLen': ctxLen,
        'autoWakeOnOpen': autoWakeOnOpen,
        'autoStopOnLeave': autoStopOnLeave,
        'idleStopSec': idleStopSec,
        'maxRuntimeHours': maxRuntimeHours,
        'kernelSlug': kernelSlug,
        'cacheDatasetSlug': cacheDatasetSlug,
        'manualTunnelUrl': manualTunnelUrl,
        'manualSessionToken': manualSessionToken,
        'useExternalApi': useExternalApi,
        'externalApiBaseUrl': externalApiBaseUrl,
        'externalApiModel': externalApiModel,
        'systemPrompt': systemPrompt,
      };

  factory AppSettings.fromJson(Map<String, dynamic> j) => AppSettings(
        modelPresetId: (j['modelPresetId'] ?? 'qwen3-coder-30b-a3b').toString(),
        customRepoId: (j['customRepoId'] ?? '').toString(),
        customFilename: (j['customFilename'] ?? '').toString(),
        ctxLen: (j['ctxLen'] is num) ? (j['ctxLen'] as num).toInt() : 32768,
        autoWakeOnOpen: j['autoWakeOnOpen'] != false,
        autoStopOnLeave: j['autoStopOnLeave'] != false,
        idleStopSec: (j['idleStopSec'] is num) ? (j['idleStopSec'] as num).toInt() : 90,
        maxRuntimeHours: (j['maxRuntimeHours'] is num) ? (j['maxRuntimeHours'] as num).toInt() : 3,
        kernelSlug: (j['kernelSlug'] ?? 'ungravity-agent').toString(),
        cacheDatasetSlug: (j['cacheDatasetSlug'] ?? 'ungravity-models').toString(),
        manualTunnelUrl: (j['manualTunnelUrl'] ?? '').toString(),
        manualSessionToken: (j['manualSessionToken'] ?? '').toString(),
        useExternalApi: j['useExternalApi'] == true,
        externalApiBaseUrl: (j['externalApiBaseUrl'] ?? 'https://cloud-api.near.ai/v1').toString(),
        externalApiModel:
            (j['externalApiModel'] ?? 'deepseek-ai/DeepSeek-V4.1-Flash-1214-abliterated').toString(),
        systemPrompt: (j['systemPrompt'] ?? defaultSystemPrompt).toString(),
      );
}
