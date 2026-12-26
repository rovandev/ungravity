import 'package:flutter_test/flutter_test.dart';
import 'package:ungravity/models/models.dart';
import 'package:ungravity/services/kaggle_api.dart';
import 'package:ungravity/services/kaggle_worker_script.dart';

void main() {
  test('Worker script includes CUDA repair, Ollama fallback, retry, resumable download, and XML fallback', () {
    final code = KaggleWorkerScript.buildAgentWorker(
      repoId: 'mradermacher/Huihui-Qwen3-Coder-30B-A3B-Instruct-abliterated-GGUF',
      filename: 'Huihui-Qwen3-Coder-30B-A3B-Instruct-abliterated.Q4_K_M.gguf',
      ctxLen: 32768,
      idleStopSec: 90,
      maxRuntimeSec: 10800,
      sessionToken: 'ug_testtoken123',
      beaconTopic: 'ugb_testtopic',
      systemPrompt: 'Test prompt',
    );
    expect(code, contains('nvidia-cuda-runtime-cu12'));
    expect(code, contains('start_ollama_fallback'));
    expect(code, contains('extract_xml_tool_calls'));
    expect(code, contains('watchdog_loop'));
    expect(code, contains('def retry('));
    expect(code, contains('def resumable_download('));
    expect(code, contains('def wait_for_tunnel_ready('));
    expect(code, contains('"--protocol", "http2"'));
    expect(code, contains('browser_open'));
    expect(code, contains('browser_click'));
    expect(code, contains('browser_screenshot'));
    expect(code, contains('web_search'));
    expect(code, contains('multi_patch'));
    expect(code, contains('start_process'));
    expect(code, contains('git_commit'));
    expect(code, contains('todo_write'));
    expect(code, contains('memory_save'));
    expect(code, contains('external_llm'));
    expect(code, contains('ug_testtoken123'));
  });

  test('Cache builder supports KGAT bearer auth, resumable download, retry, and dataset versioning', () {
    final code = KaggleWorkerScript.buildCacheDatasetScript(
      username: 'testuser',
      datasetSlug: 'UnGravity_Models!',
      kaggleSecret: 'KGAT_exampletoken',
      isBearerToken: true,
      repoId: 'mradermacher/Huihui-Qwen3-Coder-30B-A3B-Instruct-abliterated-GGUF',
      filename: 'Huihui-Qwen3-Coder-30B-A3B-Instruct-abliterated.Q4_K_M.gguf',
      beaconTopic: 'ugcb_testtopic',
      sessionToken: 'ugc_testtoken',
    );
    expect(code, contains('KAGGLE_API_TOKEN'));
    expect(code, contains('hf_hub_download'));
    expect(code, contains('curl -fL -C -'));
    expect(code, contains('def retry('));
    expect(code, contains('datasets", "version"'));
    expect(code, contains('ungravity-models'));
  });

  test('ModelPreset filenames match verified Hugging Face GGUFs', () {
    final qwenCoder = ModelPreset.defaults.firstWhere((m) => m.id == 'qwen3-coder-30b-a3b');
    final qwen38 = ModelPreset.defaults.firstWhere((m) => m.id == 'qwen38-27b');
    final ds9b = ModelPreset.defaults.firstWhere((m) => m.id == 'deepseek-v41-flash-9b-distill');
    final ds32b = ModelPreset.defaults.firstWhere((m) => m.id == 'deepseek-r1-32b');
    expect(qwenCoder.filename, 'Huihui-Qwen3-Coder-30B-A3B-Instruct-abliterated.Q4_K_M.gguf');
    expect(qwen38.filename, 'Huihui-Qwen3.8-27B-abliterated-UD-DW-Q4_K_M.gguf');
    expect(ds9b.filename, 'DeepSeek-V4.1-Flash-1017-Distill-Qwen-9B-Abliterated.i1-Q4_K_M.gguf');
    expect(ds32b.filename, 'DeepSeek-R1-Distill-Qwen-32B-abliterated-Q4_K_M.gguf');
  });

  test('ChatSession round-trips cleanly through JSON', () {
    final s = ChatSession(
      id: 'c1',
      title: 'Test session',
      messages: [
        AgentMessage(
          id: 'm1',
          role: MessageRole.assistant,
          content: 'Done',
          tools: [
            ToolEvent(id: 't1', name: 'write_file', args: {'path': 'a.py'}, linesAdded: 12, linesRemoved: 2, status: ToolStatus.done),
          ],
        ),
      ],
    );
    final decoded = ChatSession.fromJson(s.toJson());
    expect(decoded.title, 'Test session');
    expect(decoded.messages.first.tools.first.linesAdded, 12);
    expect(decoded.messages.first.tools.first.linesRemoved, 2);
  });

  test('Beacon decrypt handles invalid payload safely', () {
    expect(KaggleApi.decryptBeacon('not-valid-base64!!!', 'secret'), isNull);
  });
}
