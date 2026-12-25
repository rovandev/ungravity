import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';

class AgentClient {
  String baseUrl;
  String sessionToken;
  final http.Client _client;

  AgentClient({
    required this.baseUrl,
    required this.sessionToken,
    http.Client? client,
  }) : _client = client ?? http.Client();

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
    int maxSteps = 12,
  }) async* {
    final request = http.Request('POST', Uri.parse('$_cleanBase/agent/run'))
      ..headers.addAll(_headers)
      ..headers['Accept'] = 'text/event-stream'
      ..body = jsonEncode({
        'messages': messages,
        'system_prompt': systemPrompt,
        'temperature': temperature,
        'max_steps': maxSteps,
      });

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
