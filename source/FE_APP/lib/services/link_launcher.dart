import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// 바깥 링크를 브라우저로 넘긴다.
///
/// 실패하면 조용히 넘어가지 않고 이유를 알려 준다.
/// 눌렀는데 아무 일도 일어나지 않는 것이 사용자에게 가장 나쁘다.
Future<void> openExternalLink(
  BuildContext context,
  String url, {
  String failureMessage = '링크를 열 수 없어요',
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final uri = Uri.tryParse(url);

  var opened = false;
  if (uri != null) {
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on PlatformException {
      opened = false;
    } on MissingPluginException {
      opened = false;
    }
  }

  if (opened) return;
  messenger.showSnackBar(SnackBar(content: Text(failureMessage)));
}
