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
      subtitle: 'Abliterated · MoE (3B active) · Fast on T4×2',
      repoId: 'mradermacher/Huihui-Qwen3-Coder-30B-A3B-Instruct-abliterated-GGUF',
      filename: 'Huihui-Qwen3-Coder-30B-A3B-Instruct-abliterated.Q4_K_M.gguf',
      sizeLabel: '18.6 GB',
      tag: 'Recommended',
    ),
    ModelPreset(
      id: 'qwen38-27b',
      name: 'Qwen3.8 27B',
      subtitle: 'Abliterated · Dense 27B · Strong reasoning',
      repoId: 'huihui-ai/Huihui-Qwen3.8-27B-abliterated-GGUF',
      filename: 'Huihui-Qwen3.8-27B-abliterated-Q4_K_M.gguf',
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

  ToolEvent({
    required this.id,
    required this.name,
    required this.args,
    this.output = '',
    this.status = ToolStatus.running,
    this.durationMs = 0,
  });

  String get summary {
    if (name == 'run_command') {
      return (args['command'] ?? '').toString();
    }
    if (args.containsKey('path')) {
      return (args['path'] ?? '').toString();
    }
    if (args.containsKey('query')) {
      return '"${args['query']}"';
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
    this.systemPrompt =
        'You are UnGravity, an expert autonomous software engineering agent running inside a Linux workspace (/kaggle/working/project). Use the provided tools to inspect files, write clean code, run shell commands/tests, verify your changes, and report concisely.',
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
        systemPrompt: (j['systemPrompt'] ??
                'You are UnGravity, an expert autonomous software engineering agent running inside a Linux workspace (/kaggle/working/project). Use the provided tools to inspect files, write clean code, run shell commands/tests, verify your changes, and report concisely.')
            .toString(),
      );
}
