import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../models/models.dart';

class KaggleApiException implements Exception {
  final String message;
  final int? statusCode;
  KaggleApiException(this.message, {this.statusCode});

  @override
  String toString() => statusCode != null ? 'HTTP $statusCode: $message' : message;
}

class KaggleApi {
  static const String _base = 'https://www.kaggle.com/api/v1';
  final http.Client _client;

  KaggleApi({http.Client? client}) : _client = client ?? http.Client();

  /// Verify credentials against Kaggle's official API v1.
  Future<void> verifyCredentials(KaggleCredentials creds) async {
    // /kernels/list with group=profile works for both KGAT_ Bearer and legacy Basic auth.
    final uri = Uri.parse('$_base/kernels/list?group=profile&pageSize=1');
    final resp = await _client
        .get(uri, headers: {
          ...creds.authHeaders(),
          'Accept': 'application/json',
        })
        .timeout(const Duration(seconds: 20));
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw KaggleApiException(
        'Invalid Kaggle credentials (HTTP ${resp.statusCode}). Check your username and key/token.',
        statusCode: resp.statusCode,
      );
    }
    if (resp.statusCode >= 400) {
      // Fallback verification via /kernels/quota
      final quotaUri = Uri.parse('$_base/kernels/quota');
      final qResp = await _client
          .get(quotaUri, headers: {
            ...creds.authHeaders(),
            'Accept': 'application/json',
          })
          .timeout(const Duration(seconds: 15));
      if (qResp.statusCode == 200) return;
      if (qResp.statusCode == 401 || qResp.statusCode == 403) {
        throw KaggleApiException(
          'Invalid Kaggle credentials. Check your username and API token/key.',
          statusCode: qResp.statusCode,
        );
      }
      throw KaggleApiException(resp.body, statusCode: resp.statusCode);
    }
  }

  /// Fetch weekly GPU/TPU quota statistics from Kaggle.
  Future<QuotaInfo?> fetchQuota(KaggleCredentials creds) async {
    try {
      final uri = Uri.parse('$_base/kernels/quota');
      final resp = await _client
          .get(uri, headers: {
            ...creds.authHeaders(),
            'Accept': 'application/json',
          })
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) return null;
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final gpu = (data['gpuQuota'] ?? data['gpu_quota']) as Map<String, dynamic>?;
      final tpu = (data['tpuQuota'] ?? data['tpu_quota']) as Map<String, dynamic>?;
      final refreshRaw = (data['quotaRefreshTime'] ?? data['quota_refresh_time'])?.toString();

      double parseHours(dynamic v) {
        if (v == null) return 0;
        if (v is num) return v.toDouble() / 3600.0;
        final s = v.toString().trim();
        // Protobuf duration format e.g. "10800s" or "123.45s"
        if (s.endsWith('s')) {
          final numPart = double.tryParse(s.substring(0, s.length - 1));
          if (numPart != null) return numPart / 3600.0;
        }
        // Fallback HH:MM:SS
        final parts = s.split(':');
        if (parts.length == 3) {
          final h = double.tryParse(parts[0]) ?? 0;
          final m = double.tryParse(parts[1]) ?? 0;
          final sec = double.tryParse(parts[2]) ?? 0;
          return h + m / 60.0 + sec / 3600.0;
        }
        return double.tryParse(s) ?? 0;
      }

      return QuotaInfo(
        gpuUsedHours: parseHours(gpu?['timeUsed'] ?? gpu?['time_used']),
        gpuTotalHours: parseHours(gpu?['totalTimeAllowed'] ?? gpu?['total_time_allowed']) == 0
            ? 30.0
            : parseHours(gpu?['totalTimeAllowed'] ?? gpu?['total_time_allowed']),
        tpuUsedHours: parseHours(tpu?['timeUsed'] ?? tpu?['time_used']),
        tpuTotalHours: parseHours(tpu?['totalTimeAllowed'] ?? tpu?['total_time_allowed']),
        refreshTime: refreshRaw != null ? DateTime.tryParse(refreshRaw) : null,
      );
    } catch (_) {
      return null;
    }
  }

  /// Check if the user's private model cache dataset already exists.
  Future<bool> datasetExists(KaggleCredentials creds, String slug) async {
    try {
      final fullSlug = '${creds.username}/$slug'.toLowerCase();
      final uri = Uri.parse(
        '$_base/datasets/list?group=my&search=${Uri.encodeQueryComponent(slug)}&pageSize=20',
      );
      final resp = await _client
          .get(uri, headers: {
            ...creds.authHeaders(),
            'Accept': 'application/json',
          })
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) return false;
      final list = jsonDecode(resp.body);
      if (list is List) {
        for (final item in list) {
          if (item is Map) {
            final ref = (item['ref'] ?? item['refNullable'] ?? '').toString().toLowerCase();
            if (ref == fullSlug) return true;
          }
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Create or update & execute a Kaggle Python script kernel.
  Future<Map<String, dynamic>> pushScriptKernel({
    required KaggleCredentials creds,
    required String slug,
    required String title,
    required String code,
    required bool enableGpu,
    bool enableInternet = true,
    bool isPrivate = true,
    int? sessionTimeoutSeconds,
    List<String> datasetDataSources = const [],
  }) async {
    final uri = Uri.parse('$_base/kernels/push');
    final body = <String, dynamic>{
      'slug': '${creds.username}/$slug',
      'newTitle': title,
      'text': code,
      'language': 'python',
      'kernelType': 'script',
      'isPrivate': isPrivate,
      'enableGpu': enableGpu,
      'enableTpu': false,
      'enableInternet': enableInternet,
      'datasetDataSources': datasetDataSources,
      if (enableGpu) 'machineShape': 'NvidiaTeslaT4',
      if (sessionTimeoutSeconds != null) 'sessionTimeoutSeconds': sessionTimeoutSeconds,
    };

    final resp = await _client
        .post(
          uri,
          headers: {
            ...creds.authHeaders(),
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 30));

    if (resp.statusCode >= 400) {
      throw KaggleApiException(
        resp.body.isEmpty ? 'Failed to push Kaggle kernel.' : resp.body,
        statusCode: resp.statusCode,
      );
    }

    final decoded = jsonDecode(resp.body);
    if (decoded is Map<String, dynamic>) {
      final err = (decoded['error'] ?? decoded['errorNullable'] ?? '').toString();
      if (err.isNotEmpty) {
        throw KaggleApiException(err);
      }
      return decoded;
    }
    return {};
  }

  /// Fetch latest run status of a kernel (e.g. queued, running, complete, error).
  Future<({String status, String failureMessage})> getKernelStatus(
    KaggleCredentials creds,
    String slug,
  ) async {
    final uri = Uri.parse(
      '$_base/kernels/status?userName=${Uri.encodeQueryComponent(creds.username)}&kernelSlug=${Uri.encodeQueryComponent(slug)}',
    );
    final resp = await _client
        .get(uri, headers: {
          ...creds.authHeaders(),
          'Accept': 'application/json',
        })
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode >= 400) {
      return (status: 'unknown', failureMessage: '');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final rawStatus = (data['status'] ?? 'unknown').toString().toLowerCase();
    final shortStatus = rawStatus.split('.').last;
    final fail = (data['failureMessage'] ?? data['failure_message'] ?? '').toString();
    return (status: shortStatus, failureMessage: fail);
  }

  /// Decrypt XOR-SHA256-masked beacon payload sent by the Kaggle worker.
  static Map<String, dynamic>? decryptBeacon(String b64Cipher, String secret) {
    try {
      final data = base64Decode(b64Cipher);
      final out = Uint8List(data.length);
      List<int> block = const [];
      var counter = 0;
      for (var i = 0; i < data.length; i++) {
        if (i % 32 == 0) {
          block = sha256.convert(utf8.encode('$secret:$counter')).bytes;
          counter++;
        }
        out[i] = data[i] ^ block[i % 32];
      }
      final text = utf8.decode(out);
      final decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  /// Poll ntfy.sh private topic for encrypted UnGravity readiness/status beacons.
  Stream<Map<String, dynamic>> watchBeacons({
    required String topic,
    required String sessionToken,
    required DateTime since,
  }) async* {
    final unixSince = (since.millisecondsSinceEpoch ~/ 1000) - 5;
    final uri = Uri.parse('https://ntfy.sh/$topic/json?since=$unixSince');
    final request = http.Request('GET', uri);
    final response = await _client.send(request);
    if (response.statusCode >= 400) {
      throw KaggleApiException('Beacon stream error', statusCode: response.statusCode);
    }
    final lines = response.stream.transform(utf8.decoder).transform(const LineSplitter());
    await for (final line in lines) {
      if (line.trim().isEmpty) continue;
      try {
        final env = jsonDecode(line) as Map<String, dynamic>;
        if (env['event'] != 'message') continue;
        final msgStr = (env['message'] ?? '').toString();
        final outer = jsonDecode(msgStr) as Map<String, dynamic>;
        if (outer['ug'] != 1 || outer['d'] == null) continue;
        final decrypted = decryptBeacon(outer['d'].toString(), sessionToken);
        if (decrypted != null) {
          yield decrypted;
        }
      } catch (_) {
        // Ignore malformed/unrelated lines
      }
    }
  }
}
