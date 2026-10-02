import 'package:flutter_test/flutter_test.dart';
import 'package:oneulman_app/services/update_checker.dart';

void main() {
  test('디버그 빌드는 운영 APK 업데이트를 확인하지 않는다', () async {
    expect(UpdateChecker.supportsSelfUpdate, isFalse);
    expect(await UpdateChecker.check(), isNull);
  });

  test('업데이트 응답을 파싱하고 크기를 표시한다', () {
    final update = UpdateInfo.tryParse({
      'versionCode': 37,
      'versionName': '1.0.1',
      'downloadUrl': 'https://example.test/app.apk',
      'apkBytes': 60 * 1024 * 1024,
    });

    expect(update, isNotNull);
    expect(update!.versionCode, 37);
    expect(update.sizeLabel, '약 60MB');
  });
}
