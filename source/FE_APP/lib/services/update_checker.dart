import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'api_client.dart';

/// 배포된 최신 빌드 정보.
class UpdateInfo {
  const UpdateInfo({
    required this.versionCode,
    required this.versionName,
    required this.downloadUrl,
    this.notes,
    this.apkBytes,
  });

  /// CI 파이프라인 번호. 빌드마다 증가한다.
  final int versionCode;

  final String versionName;
  final String downloadUrl;

  /// 릴리스 노트로 보여 줄 커밋 제목.
  final String? notes;

  /// APK 크기(바이트). 다운로드 용량 안내에 쓴다.
  final int? apkBytes;

  /// `약 47MB` 형태의 용량 안내. 크기를 모르면 `null`.
  String? get sizeLabel {
    final bytes = apkBytes;
    if (bytes == null || bytes <= 0) return null;
    return '약 ${(bytes / (1024 * 1024)).round()}MB';
  }

  static UpdateInfo? tryParse(Map<String, Object?> json) {
    final versionCode = (json['versionCode'] as num?)?.toInt();
    final downloadUrl = json['downloadUrl'] as String?;
    if (versionCode == null || downloadUrl == null || downloadUrl.isEmpty) {
      return null;
    }
    return UpdateInfo(
      versionCode: versionCode,
      versionName: (json['versionName'] as String?) ?? '',
      downloadUrl: downloadUrl,
      notes: json['notes'] as String?,
      apkBytes: (json['apkBytes'] as num?)?.toInt(),
    );
  }
}

/// 새 APK 가 올라왔는지 확인한다.
///
/// 안드로이드는 스토어를 거치지 않은 앱을 스스로 업데이트하지 못한다.
/// 그래서 앱이 켜질 때 서버에 최신 빌드를 물어보고, 더 새 것이 있으면
/// 사용자에게 받으러 갈지 물어보는 방식으로 처리한다.
abstract final class UpdateChecker {
  /// 운영용 Android 릴리스 APK만 서버 APK로 자기 업데이트할 수 있다.
  ///
  /// `flutter run`으로 설치한 디버그 앱은 운영 APK와 서명이 달라 Android가
  /// 업데이트를 거부한다. 잘못된 다운로드 안내를 띄우지 않도록 여기서 막는다.
  static bool get supportsSelfUpdate =>
      kReleaseMode && defaultTargetPlatform == TargetPlatform.android;

  /// 새 버전이 있으면 그 정보를, 없거나 확인할 수 없으면 `null`.
  ///
  /// 실패는 조용히 삼킨다. 업데이트 확인은 부가 기능이라
  /// 실패했다고 앱 사용을 막을 이유가 없다.
  static Future<UpdateInfo?> check() async {
    if (!supportsSelfUpdate) return null;
    final current = await currentVersionCode();
    if (current == null) return null;

    try {
      final latest = UpdateInfo.tryParse(
        await ApiClient.instance.fetchLatestBuild(),
      );
      if (latest == null) return null;
      return latest.versionCode > current ? latest : null;
    } on ApiException {
      return null;
    }
  }

  /// 지금 설치된 앱의 versionCode. 알 수 없으면 `null`.
  static Future<int?> currentVersionCode() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return int.tryParse(info.buildNumber);
    } on MissingPluginException {
      // 테스트나 플러그인이 없는 환경.
      return null;
    } on PlatformException {
      return null;
    }
  }
}
