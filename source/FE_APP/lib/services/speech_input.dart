import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// 말로 찾기에 쓰는 음성 인식.
///
/// 기기에 내장된 인식기(안드로이드는 구글 음성 서비스)를 쓴다. 서버도 키도
/// 필요 없다. 테스트와 인식기가 없는 기기를 위해 인터페이스로 분리한다.
abstract class SpeechInput {
  /// 앱 전역 인스턴스. 테스트에서 가짜로 바꿔 끼운다.
  static SpeechInput instance = SpeechToTextInput();

  /// 인식기를 준비한다. 마이크 권한을 묻고, 없거나 거부되면 false.
  Future<bool> initialize();

  /// 듣기 시작. 말이 바뀔 때마다 [onResult] 가 오고 마지막에 `isFinal` 이 true.
  /// 듣기가 끝나면(말이 멈추거나 오류) [onDone] 을 부른다.
  Future<void> listen({
    required void Function(String text, bool isFinal) onResult,
    required VoidCallback onDone,
  });

  /// 지금까지 들은 것으로 마무리한다.
  Future<void> stop();

  /// 들은 것을 버리고 멈춘다.
  Future<void> cancel();
}

class SpeechToTextInput implements SpeechInput {
  final SpeechToText _speech = SpeechToText();
  bool _ready = false;
  VoidCallback? _onDone;

  @override
  Future<bool> initialize() async {
    if (_ready) return true;
    try {
      _ready = await _speech.initialize(
        onStatus: _handleStatus,
        onError: _handleError,
      );
    } catch (error) {
      debugPrint('음성 인식 초기화 실패: $error');
      _ready = false;
    }
    return _ready;
  }

  void _handleStatus(String status) {
    // 'listening' → 'notListening' → 'done'. 끝나는 쪽만 알린다.
    if (status == 'done' || status == 'notListening') {
      final done = _onDone;
      _onDone = null;
      done?.call();
    }
  }

  void _handleError(SpeechRecognitionError error) {
    debugPrint('음성 인식 오류: ${error.errorMsg}');
    final done = _onDone;
    _onDone = null;
    done?.call();
  }

  @override
  Future<void> listen({
    required void Function(String text, bool isFinal) onResult,
    required VoidCallback onDone,
  }) async {
    if (!_ready && !await initialize()) {
      onDone();
      return;
    }
    _onDone = onDone;
    await _speech.listen(
      onResult: (result) =>
          onResult(result.recognizedWords, result.finalResult),
      listenOptions: SpeechListenOptions(
        localeId: 'ko_KR',
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.search,
        // 말을 멈추면 알아서 끝낸다. 2초는 문장 중간에 숨 고르는 사이에도
        // 끊겨서 6초로 늘렸다. 전체 길이는 30초까지 듣는다.
        pauseFor: const Duration(seconds: 6),
        listenFor: const Duration(seconds: 30),
      ),
    );
  }

  @override
  Future<void> stop() => _speech.stop();

  @override
  Future<void> cancel() {
    _onDone = null;
    return _speech.cancel();
  }
}
