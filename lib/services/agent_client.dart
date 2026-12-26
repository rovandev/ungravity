import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../models/models.dart';

class AgentClient {
  String baseUrl;
  String sessionToken;
  final http.Client _client;

  static final Map<String, (String ip, DateTime expires)> _dohCache = {};

  AgentClient({
    required this.baseUrl,
    required this.sessionToken,
    http.Client? client,
  }) : _client = client ?? _createResilientClient();

  /// Resolves a hostname via DNS-over-HTTPS (Cloudflare 1.1.1.1, then Google).
  static Future<String> resolveViaDoH(String host) async {
    final now = DateTime.now();
    final cached = _dohCache[host];
    if (cached != null && cached.$2.isAfter(now)) return cached.$1;

    final c = HttpClient();
    c.connectionTimeout = const Duration(seconds: 6);
    try {
      for (final endpoint in [
        'https://1.1.1.1/dns-query?name=${Uri.encodeQueryComponent(host)}&type=A',
        'https://dns.google/resolve?name=${Uri.encodeQueryComponent(host)}&type=A',
      ]) {
        try {
          final req = await c.getUrl(Uri.parse(endpoint));
          req.headers.set('Accept', 'application/dns-json');
          final resp = await req.close().timeout(const Duration(seconds: 6));
          final body = await resp.transform(utf8.decoder).join();
          if (resp.statusCode != 200) continue;
          final j = jsonDecode(body) as Map<String, dynamic>;
          final answers = j['Answer'] as List<dynamic>? ?? const [];
          for (final a in answers) {
            if (a is Map && a['type'] == 1 && a['data'] is String) {
              final ip = (a['data'] as String).trim();
              if (ip.isNotEmpty) {
                _dohCache[host] = (ip, now.add(const Duration(minutes: 5)));
                return ip;
              }
            }
          }
        } catch (_) {}
      }
    } finally {
      c.close(force: true);
    }
    throw SocketException('DoH lookup failed for $host');
  }

  /// Creates an HTTP client that uses system DNS first, and automatically falls back
  /// to DoH (1.1.1.1 / dns.google) with full TLS SNI verification if system DNS fails
  /// (common with freshly created *.trycloudflare.com subdomains on mobile ISPs).
  static http.Client _createResilientClient() {
    final hc = HttpClient();
    hc.connectionTimeout = const Duration(seconds: 10);
    hc.connectionFactory = (Uri uri, String? proxyHost, int? proxyPort) async {
      final port = uri.hasPort ? uri.port : (uri.scheme == 'https' ? 443 : 80);
      if (proxyHost != null && proxyHost.isNotEmpty) {
        return Socket.startConnect(proxyHost, proxyPort ?? port);
      }

      String? targetIp;
      try {
        final addrs = await InternetAddress.lookup(uri.host).timeout(const Duration(seconds: 4));
        if (addrs.isNotEmpty) {
          targetIp = addrs.first.address;
        }
      } catch (_) {
        // Fall through to DoH below.
      }

      targetIp ??= await resolveViaDoH(uri.host);
      final target = InternetAddress(targetIp);

      if (uri.scheme == 'https') {
        final raw = await Socket.connect(target, port, timeout: const Duration(seconds: 10));
        final tls = await SecureSocket.secure(raw, host: uri.host);
        return ConnectionTask.fromSocket(Future.value(tls), () => tls.destroy());
      }
      return Socket.startConnect(target, port);
    };
    return IOClient(hc);
  }

  void close() => _client.close();

  String get _cleanBase => baseUrl.trim().replaceAll(RegExp(r'/+$'), '');

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $sessionToken',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  Future<TelemetryData> fetchHealth() async {
    final resp = await _client
        .get(Uri.parse('$_cleanBase/health'), headers: _headers)
        .timeout(const Duration(seconds: 12));
    if (resp.statusCode != 200) {
      throw Exception('Health check failed (${resp.statusCode})');
    }
    return TelemetryData.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<void> sendHeartbeat() async {
    await _client
        .post(Uri.parse('$_cleanBase/heartbeat'), headers: _headers)
        .timeout(const Duration(seconds: 8));
  }

  Future<void> stopGeneration() async {
    await _client
        .post(Uri.parse('$_cleanBase/agent/stop'), headers: _headers)
        .timeout(const Duration(seconds: 8));
  }

  Future<void> requestShutdown() async {
    await _client
        .post(Uri.parse('$_cleanBase/shutdown'), headers: _headers)
        .timeout(const Duration(seconds: 8));
  }

  Future<List<WorkspaceEntry>> listFiles([String path = '.']) async {
    final uri = Uri.parse('$_cleanBase/files?path=${Uri.encodeQueryComponent(path)}');
    final resp = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      throw Exception('Failed to list files (${resp.statusCode})');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final list = (data['entries'] as List<dynamic>? ?? []);
    return list
        .map((e) => WorkspaceEntry.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<String> readFile(String path) async {
    final uri = Uri.parse('$_cleanBase/file?path=${Uri.encodeQueryComponent(path)}');
    final resp = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      throw Exception('Failed to read file (${resp.statusCode})');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return (data['content'] ?? '').toString();
  }

  Future<void> writeFile(String path, String content) async {
    final resp = await _client
        .post(
          Uri.parse('$_cleanBase/file'),
          headers: _headers,
          body: jsonEncode({'path': path, 'content': content}),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      throw Exception('Failed to save file (${resp.statusCode})');
    }
  }

  Future<void> deleteFile(String path) async {
    final uri = Uri.parse('$_cleanBase/file?path=${Uri.encodeQueryComponent(path)}');
    final resp = await _client.delete(uri, headers: _headers).timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      throw Exception('Failed to delete file (${resp.statusCode})');
    }
  }

  Future<TerminalEntry> runTerminal(String command) async {
    final resp = await _client
        .post(
          Uri.parse('$_cleanBase/terminal'),
          headers: _headers,
          body: jsonEncode({'command': command}),
        )
        .timeout(const Duration(seconds: 190));
    if (resp.statusCode != 200) {
      throw Exception('Terminal error (${resp.statusCode}): ${resp.body}');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return TerminalEntry(
      command: command,
      output: (data['output'] ?? '').toString(),
      exitCode: (data['exit_code'] is num) ? (data['exit_code'] as num).toInt() : -1,
      durationMs: (data['duration_ms'] is num) ? (data['duration_ms'] as num).toInt() : 0,
      timestamp: DateTime.now(),
    );
  }

  Stream<Map<String, dynamic>> streamAgent({
    required List<Map<String, String>> messages,
    required String systemPrompt,
    double temperature = 0.25,
    int maxSteps = 30,
    Map<String, String>? externalLlm,
  }) async* {
    final payload = <String, dynamic>{
      'messages': messages,
      'system_prompt': systemPrompt,
      'temperature': temperature,
      'max_steps': maxSteps,
    };
    if (externalLlm != null && externalLlm.isNotEmpty) {
      payload['external_llm'] = externalLlm;
    }

    final request = http.Request('POST', Uri.parse('$_cleanBase/agent/run'))
      ..headers.addAll(_headers)
      ..headers['Accept'] = 'text/event-stream'
      ..body = jsonEncode(payload);

    final response = await _client.send(request);
    if (response.statusCode != 200) {
      final errBody = await response.stream.bytesToString();
      throw Exception('Agent HTTP ${response.statusCode}: $errBody');
    }

    final lines = response.stream.transform(utf8.decoder).transform(const LineSplitter());
    await for (final line in lines) {
      if (!line.startsWith('data:')) continue;
      final raw = line.substring(5).trim();
      if (raw.isEmpty || raw == '[DONE]') continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          yield decoded;
        }
      } catch (_) {}
    }
  }
}
