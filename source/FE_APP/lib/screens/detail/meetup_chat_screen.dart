import 'package:flutter/material.dart';

import '../../models/meetup.dart';
import '../../services/meetup_chat_controller.dart';
import '../../widgets/report_sheet.dart';

/// 동행 방 대화. 참여자만 들어온다.
///
/// 몇 초마다 새 글을 당겨 오는 방식이라 앱을 보고 있을 때만 갱신된다.
/// 알림은 없다. 그 점은 화면 위에 적어 둔다.
class MeetupChatScreen extends StatefulWidget {
  const MeetupChatScreen({
    super.key,
    required this.meetup,
    required this.contentTitle,
  });

  final Meetup meetup;
  final String contentTitle;

  static Future<void> open(
    BuildContext context, {
    required Meetup meetup,
    required String contentTitle,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            MeetupChatScreen(meetup: meetup, contentTitle: contentTitle),
      ),
    );
  }

  @override
  State<MeetupChatScreen> createState() => _MeetupChatScreenState();
}

class _MeetupChatScreenState extends State<MeetupChatScreen> {
  late final MeetupChatController _chat = MeetupChatController(
    widget.meetup.id,
  );
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  int _shownCount = 0;

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
    _chat.addListener(_onChat);
    _chat.start();
  }

  @override
  void dispose() {
    _chat.removeListener(_onChat);
    _chat.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onChat() {
    // 새 글이 붙으면 맨 아래로. 위로 올려 읽는 중이면 방해하지 않는다.
    final count = _chat.messages.length;
    if (count != _shownCount) {
      _shownCount = count;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        final nearBottom =
            _scroll.position.maxScrollExtent - _scroll.offset < 160;
        if (nearBottom || count <= 1) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    final error = await _chat.send(text);
    if (!mounted) return;
    if (error != null) {
      _input.text = text;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: '뒤로',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.contentTitle,
              style: textTheme.titleMedium,
              overflow: TextOverflow.ellipsis,
            ),
            AnimatedBuilder(
              animation: _chat,
              builder: (context, _) => Text(
                '${widget.meetup.meetAt} · ${_chat.memberCount > 0 ? _chat.memberCount : widget.meetup.memberCount}명',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          // 모집 글 신고는 방 안에서 한다. 내가 올린 글의 방에는 없다.
          if (!widget.meetup.mine)
            ReportIconButton(
              target: ReportTarget.meetup,
              targetId: widget.meetup.id,
              title: '모집 글 신고',
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            color: scheme.surfaceContainerLow,
            child: Text(
              '이 방은 앱을 보고 있을 때만 새 글이 와요. 알림은 가지 않아요. '
              '문제가 있는 메시지는 길게 눌러, 모집 글은 오른쪽 위 깃발로 신고할 수 있어요.',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: AnimatedBuilder(
              animation: _chat,
              builder: (context, _) {
                if (!_chat.loaded) {
                  if (_chat.error != null) {
                    return _Notice(
                      text: _chat.error!,
                      action: OutlinedButton(
                        onPressed: _chat.poll,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                        ),
                        child: const Text('다시 시도'),
                      ),
                    );
                  }
                  return const Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    ),
                  );
                }
                final messages = _chat.messages;
                if (messages.isEmpty) {
                  return const _Notice(text: '아직 대화가 없어요. 먼저 인사를 건네 보세요');
                }
                return ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final message = messages[index];
                    final previous = index == 0 ? null : messages[index - 1];
                    final showName =
                        !message.mine &&
                        (previous == null ||
                            previous.mine ||
                            previous.nickname != message.nickname);
                    final bubble = _Bubble(
                      message: message,
                      showName: showName,
                    );
                    if (message.mine) return bubble;
                    // 남의 말풍선은 길게 눌러 신고한다.
                    return GestureDetector(
                      onLongPress: () => showReportSheet(
                        context,
                        target: ReportTarget.meetupMessage,
                        targetId: message.id,
                        title: '${message.nickname} 님의 메시지 신고',
                      ),
                      child: bubble,
                    );
                  },
                );
              },
            ),
          ),
          // 보내는 중 표시는 채팅 상태를 따라가야 한다. 입력 줄도 구독한다.
          AnimatedBuilder(
            animation: _chat,
            builder: (context, _) => _InputBar(
              controller: _input,
              sending: _chat.sending,
              onSend: _send,
            ),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 12), action!],
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.showName});

  final MeetupMessage message;
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final mine = message.mine;
    final time =
        '${message.createdAt.hour.toString().padLeft(2, '0')}:'
        '${message.createdAt.minute.toString().padLeft(2, '0')}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: mine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          if (showName)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 3),
              child: Text(
                message.nickname,
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          Row(
            mainAxisAlignment: mine
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (mine) ...[
                Text(
                  time,
                  style: textTheme.labelSmall?.copyWith(color: scheme.outline),
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  decoration: BoxDecoration(
                    color: mine
                        ? scheme.primary
                        : scheme.surfaceContainerLowest,
                    border: mine
                        ? null
                        : Border.all(color: scheme.outlineVariant),
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(18),
                      topRight: const Radius.circular(18),
                      bottomLeft: Radius.circular(mine ? 18 : 6),
                      bottomRight: Radius.circular(mine ? 6 : 18),
                    ),
                  ),
                  child: Text(
                    message.body,
                    style: textTheme.bodyMedium?.copyWith(
                      color: mine ? scheme.onPrimary : scheme.onSurface,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
              if (!mine) ...[
                const SizedBox(width: 6),
                Text(
                  time,
                  style: textTheme.labelSmall?.copyWith(color: scheme.outline),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _InputBar extends StatelessWidget {
  const _InputBar({
    required this.controller,
    required this.sending,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final canSend = controller.text.trim().isNotEmpty && !sending;
    return Container(
      padding: EdgeInsets.fromLTRB(
        12,
        8,
        8,
        8 + MediaQuery.paddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              minLines: 1,
              maxLines: 4,
              maxLength: 300,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => canSend ? onSend() : null,
              decoration: InputDecoration(
                hintText: '메시지를 입력하세요',
                counterText: '',
                isDense: true,
                filled: true,
                fillColor: scheme.surfaceContainerLowest,
                contentPadding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(22),
                  borderSide: BorderSide(color: scheme.outlineVariant),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(22),
                  borderSide: BorderSide(color: scheme.outlineVariant),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton.filled(
            tooltip: '보내기',
            onPressed: canSend ? onSend : null,
            icon: sending
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.arrow_upward_rounded),
          ),
        ],
      ),
    );
  }
}
