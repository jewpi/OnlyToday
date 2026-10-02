import 'package:flutter/material.dart';

import '../services/api_client.dart';

/// 신고 대상 종류. 서버의 target_type 과 같은 값이다.
enum ReportTarget {
  review('review'),
  meetup('meetup'),
  meetupMessage('meetup_message');

  const ReportTarget(this.wire);

  final String wire;
}

/// 신고 사유. 서버의 reason 과 같은 값이다.
enum ReportReason {
  spam('spam', '스팸·광고'),
  abuse('abuse', '욕설·비방'),
  inappropriate('inappropriate', '부적절한 내용'),
  other('other', '기타');

  const ReportReason(this.wire, this.label);

  final String wire;
  final String label;
}

/// 신고 시트를 열고 결과를 스낵바로 알린다.
///
/// 같은 사람이 같은 대상을 여러 번 신고해도 서버는 하나로 친다. 서로 다른
/// 사람의 신고가 쌓이면 서버가 목록에서 숨긴다.
Future<void> showReportSheet(
  BuildContext context, {
  required ReportTarget target,
  required String targetId,
  String? title,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final result = await showModalBottomSheet<_ReportDraft>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ReportSheet(title: title),
  );
  if (result == null) return;
  try {
    final hidden = await ApiClient.instance.report(
      targetType: target.wire,
      targetId: targetId,
      reason: result.reason.wire,
      detail: result.detail,
    );
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          hidden ? '신고가 접수됐어요. 신고가 쌓여 목록에서 숨겼어요' : '신고가 접수됐어요. 확인 후 조치할게요',
        ),
      ),
    );
  } on ApiException catch (e) {
    // 서버 원문(예: Not Found)을 그대로 보이지 않는다. 연결 문제만 그대로 알린다.
    messenger.showSnackBar(
      SnackBar(
        content: Text(e.isNetwork ? e.message : '신고를 보내지 못했어요. 잠시 후 다시 시도해주세요'),
      ),
    );
  }
}

/// 작은 신고 버튼. 남의 글 옆에 붙인다.
class ReportIconButton extends StatelessWidget {
  const ReportIconButton({
    super.key,
    required this.target,
    required this.targetId,
    this.title,
  });

  final ReportTarget target;
  final String targetId;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: '신고',
      visualDensity: VisualDensity.compact,
      onPressed: () => showReportSheet(
        context,
        target: target,
        targetId: targetId,
        title: title,
      ),
      icon: Icon(Icons.flag_outlined, size: 20, color: scheme.onSurfaceVariant),
    );
  }
}

class _ReportDraft {
  const _ReportDraft(this.reason, this.detail);

  final ReportReason reason;
  final String detail;
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({this.title});

  final String? title;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  ReportReason? _reason;
  final TextEditingController _detail = TextEditingController();

  @override
  void dispose() {
    _detail.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.title ?? '신고하기', style: textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            '신고가 여러 사람에게서 쌓이면 목록에서 숨겨져요. 허위 신고는 삼가 주세요.',
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          RadioGroup<ReportReason>(
            groupValue: _reason,
            onChanged: (value) => setState(() => _reason = value),
            child: Column(
              children: [
                for (final reason in ReportReason.values)
                  RadioListTile<ReportReason>(
                    value: reason,
                    title: Text(reason.label),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _detail,
            maxLength: 200,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: '자세한 내용 (선택)',
              hintText: '무엇이 문제였는지 짧게 적어 주세요',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _reason == null
                ? null
                : () =>
                      Navigator.of(context)
                          .pop(_ReportDraft(_reason!, _detail.text.trim())),
            child: const Text('신고하기'),
          ),
        ],
      ),
    );
  }
}
