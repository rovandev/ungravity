import 'package:flutter_test/flutter_test.dart';
import 'package:ungravity/services/kaggle_api.dart';
import 'package:ungravity/services/kaggle_worker_script.dart';

void main() {
  test('Worker script generates cleanly with required tokens', () {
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
    expect(code, contains('llama-server'));
    expect(code, contains('--tensor-split'));
    expect(code, contains('watchdog_loop'));
    expect(code, contains('ug_testtoken123'));
  });

  test('Beacon decrypt handles invalid payload safely', () {
    expect(KaggleApi.decryptBeacon('not-valid-base64!!!', 'secret'), isNull);
  });
}
