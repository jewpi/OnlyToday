import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:oneulman_app/models/recommendation_feed.dart';
import 'package:oneulman_app/services/api_client.dart';
import 'package:oneulman_app/services/reliable_interaction_service.dart';
import 'package:oneulman_app/widgets/recommendation_exposure.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'support/test_env.dart';

void main() {
  setUp(() {
    resetAppForTest();
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  tearDown(() {
    ReliableInteractionService.instance.resetForTest();
  });

  testWidgets('추천 응답만 받은 경우에는 노출로 기록하지 않는다', (tester) async {
    final feed = RecommendationFeed.fromJson(FakeApi.feed());
    ReliableInteractionService.instance.prepareFeed(feed);

    await tester.pump(const Duration(milliseconds: 500));

    expect(postedInteractions, isEmpty);
  });

  test('같은 추천 카드의 노출은 요청별로 한 번만 전송한다', () async {
    final feed = RecommendationFeed.fromJson(FakeApi.feed());
    final item = feed.all.first;
    ReliableInteractionService.instance.prepareFeed(feed);

    await ReliableInteractionService.instance.recordVisibleImpression(
      item.id,
      feed.requestId,
    );
    await ReliableInteractionService.instance.recordVisibleImpression(
      item.id,
      feed.requestId,
    );
    await Future<void>.delayed(const Duration(milliseconds: 500));

    expect(
      postedInteractions.where((event) => event['action'] == 'IMPRESSION'),
      hasLength(1),
    );
  });

  testWidgets('카드가 절반 이상 0.8초 보이면 노출을 한 번만 기록한다', (tester) async {
    final feed = RecommendationFeed.fromJson(FakeApi.feed());
    final item = feed.all.first;
    var exposed = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 200,
            height: 200,
            child: RecommendationExposure(
              contentId: item.id,
              requestId: feed.requestId,
              active: true,
              onExposed: () => exposed++,
              child: const ColoredBox(color: Colors.orange),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    VisibilityDetectorController.instance.notifyNow();
    await tester.pump();
    await tester.pump(RecommendationExposure.minimumExposure);
    expect(exposed, 1);

    await tester.pump(const Duration(seconds: 1));
    expect(exposed, 1);
  });

  test('전송 실패 행동을 보관하고 다음 전송에서 재시도한다', () async {
    ApiClient.instance = ApiClient(
      httpClient: MockClient((_) async => http.Response('{}', 503)),
    );

    await ReliableInteractionService.instance.recordInteraction(
      'event-offline',
      'CLICK',
    );
    await Future<void>.delayed(const Duration(milliseconds: 500));

    var preferences = await SharedPreferences.getInstance();
    expect(
      preferences.getString(ReliableInteractionService.pendingStorageKey),
      isNotNull,
    );

    final retried = <Map<String, Object?>>[];
    ApiClient.instance = ApiClient(
      httpClient: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, Object?>;
        for (final value in body['interactions'] as List) {
          retried.add((value as Map).cast<String, Object?>());
        }
        return http.Response(
          jsonEncode({'accepted': true, 'acceptedCount': retried.length}),
          202,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await ReliableInteractionService.instance.flushPending();

    preferences = await SharedPreferences.getInstance();
    expect(retried, hasLength(1));
    expect(retried.single['clientEventId'], isNotEmpty);
    expect(
      preferences.getString(ReliableInteractionService.pendingStorageKey),
      isNull,
    );
  });
}
