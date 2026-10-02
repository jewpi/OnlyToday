import 'package:flutter/material.dart';

import '../../models/meetup.dart';
import '../../models/recommendation.dart';
import '../../services/profile_store.dart';
import '../../services/meetups_controller.dart';
import 'meetup_chat_screen.dart';

/// 상세 화면의 동행 탭. 이 콘텐츠에 "같이 갈 사람" 모집 글만 보인다.
///
/// 글은 인원(2~4명), 만날 시간·장소 한 줄, 한마디로 짧다. 콘텐츠 종료일이
/// 지나면 서버 목록에서 사라진다. 참여하면 방 안에서 대화할 수 있다.
class MeetupTab extends StatelessWidget {
  const MeetupTab({super.key, required this.controller, required this.item});

  final MeetupsController controller;
  final Recommendation item;

  Future<void> _openComposer(BuildContext context) async {
    final result = await showModalBottomSheet<_MeetupDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _MeetupComposerSheet(),
    );
    if (result == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final error = await controller.create(
      capacity: result.capacity,
      meetAt: result.meetAt,
      note: result.note,
    );
    messenger.showSnackBar(
      SnackBar(content: Text(error ?? '모집 글을 올렸어요. 참여자가 오면 방에서 얘기해요')),
    );
  }

  Future<void> _join(BuildContext context, Meetup meetup) async {
    final messenger = ScaffoldMessenger.of(context);
    final error = await controller.join(meetup.id);
    if (!context.mounted) return;
    if (error != null) {
      messenger.showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    messenger.showSnackBar(const SnackBar(content: Text('참여했어요. 방에서 인사해 보세요')));
  }

  Future<void> _leave(BuildContext context, Meetup meetup) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(meetup.mine ? '모집을 닫을까요?' : '참여를 취소할까요?'),
        content: Text(
          meetup.mine
              ? '글이 사라지고 방 대화도 함께 지워져요.'
              : '방 대화를 더 볼 수 없어요. 다시 참여할 수는 있어요.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('아니요'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            child: Text(meetup.mine ? '닫기' : '취소하기'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final error = await controller.leave(meetup.id);
    messenger.showSnackBar(
      SnackBar(
        content: Text(error ?? (meetup.mine ? '모집을 닫았어요' : '참여를 취소했어요')),
      ),
    );
  }

  void _openChat(BuildContext context, Meetup meetup) {
    MeetupChatScreen.open(context, meetup: meetup, contentTitle: item.title);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final list = controller.list;
        if (list == null) {
          if (controller.loading) return const _Loading();
          return _LoadFailed(
            message: controller.error ?? '동행 모집을 불러올 수 없어요',
            onRetry: controller.load,
          );
        }
        final mine = list.mine;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Intro(count: list.count, endDate: controller.endDate),
            const SizedBox(height: 14),
            if (mine == null)
              FilledButton.icon(
                onPressed: controller.busy
                    ? null
                    : () => _openComposer(context),
                icon: const Icon(Icons.group_add_rounded, size: 20),
                label: const Text('같이 갈 사람 모집하기'),
              )
            else
              _MineBanner(meetup: mine, onChat: () => _openChat(context, mine)),
            const SizedBox(height: 20),
            if (list.items.isEmpty)
              const _Empty()
            else
              for (final meetup in list.items) ...[
                _MeetupCard(
                  meetup: meetup,
                  busy: controller.busy,
                  onJoin: () => _join(context, meetup),
                  onLeave: () => _leave(context, meetup),
                  onChat: () => _openChat(context, meetup),
                ),
                const SizedBox(height: 10),
              ],
          ],
        );
      },
    );
  }
}

class _MeetupDraft {
  const _MeetupDraft({
    required this.capacity,
    required this.meetAt,
    required this.note,
  });

  final int capacity;
  final String meetAt;
  final String note;
}

/// 모집 글 쓰기 시트. 인원 → 시간·장소 → 한마디.
class _MeetupComposerSheet extends StatefulWidget {
  const _MeetupComposerSheet();

  @override
  State<_MeetupComposerSheet> createState() => _MeetupComposerSheetState();
}

class _MeetupComposerSheetState extends State<_MeetupComposerSheet> {
  int _capacity = 2;
  final TextEditingController _meetAt = TextEditingController();
  final TextEditingController _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    _meetAt.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _meetAt.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final name = ProfileStore.instance.displayName;
    final canSubmit = _meetAt.text.trim().isNotEmpty;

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
          Text('같이 갈 사람 모집', style: textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            name == null
                ? '익명으로 올라가요 · 마이 탭에서 닉네임을 정할 수 있어요'
                : '$name 님 이름으로 올라가요',
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 18),
          Text('몇 명이 갈까요? (나 포함)', style: textTheme.labelLarge),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final n in const [2, 3, 4]) ...[
                ChoiceChip(
                  label: Text('$n명'),
                  selected: _capacity == n,
                  onSelected: (_) => setState(() => _capacity = n),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _meetAt,
            autofocus: true,
            maxLength: 60,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '만날 시간과 장소',
              hintText: '예: 18:30 정문 매표소 앞',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _note,
            maxLength: 100,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: '한마디 (선택)',
              hintText: '예: 조용히 관람하고 근처에서 커피 한 잔 어때요',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: canSubmit
                ? () => Navigator.of(context).pop(
                    _MeetupDraft(
                      capacity: _capacity,
                      meetAt: _meetAt.text.trim(),
                      note: _note.text.trim(),
                    ),
                  )
                : null,
            child: const Text('모집 글 올리기'),
          ),
        ],
      ),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro({required this.count, required this.endDate});

  final int count;
  final DateTime endDate;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(Icons.groups_rounded, color: scheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  count == 0 ? '아직 동행 모집이 없어요' : '동행 모집 $count개',
                  style: textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  '${endDate.month}월 ${endDate.day}일이 지나면 모집 글이 사라져요',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 내가 올렸거나 참여 중인 글. 방으로 바로 들어가는 길.
class _MineBanner extends StatelessWidget {
  const _MineBanner({required this.meetup, required this.onChat});

  final Meetup meetup;
  final VoidCallback onChat;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  meetup.mine
                      ? '내가 모집 중 · ${meetup.headcountLabel}'
                      : '참여 중 · ${meetup.headcountLabel}',
                  style: textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  meetup.meetAt,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          FilledButton.icon(
            onPressed: onChat,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 42),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            icon: const Icon(Icons.chat_bubble_rounded, size: 18),
            label: const Text('방 열기'),
          ),
        ],
      ),
    );
  }
}

class _MeetupCard extends StatelessWidget {
  const _MeetupCard({
    required this.meetup,
    required this.busy,
    required this.onJoin,
    required this.onLeave,
    required this.onChat,
  });

  final Meetup meetup;
  final bool busy;
  final VoidCallback onJoin;
  final VoidCallback onLeave;
  final VoidCallback onChat;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final muted = textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);

    final Widget action;
    if (meetup.joined) {
      action = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
            onPressed: busy ? null : onLeave,
            style: TextButton.styleFrom(
              foregroundColor: scheme.onSurfaceVariant,
              visualDensity: VisualDensity.compact,
            ),
            child: Text(meetup.mine ? '모집 닫기' : '참여 취소'),
          ),
          const SizedBox(width: 4),
          OutlinedButton.icon(
            onPressed: onChat,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
            label: const Text('대화'),
          ),
        ],
      );
    } else if (meetup.full) {
      action = Text(
        '마감',
        style: textTheme.labelLarge?.copyWith(color: scheme.outline),
      );
    } else {
      action = FilledButton(
        onPressed: busy ? null : onJoin,
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
        child: const Text('참여하기'),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: meetup.joined ? scheme.primary : scheme.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Avatar(
                nickname: meetup.hostNickname,
                url: meetup.hostProfileImageUrl,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${meetup.hostNickname}${meetup.mine ? ' (나)' : ''}',
                      style: textTheme.titleSmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '${meetup.headcountLabel}${meetup.full ? ' · 마감' : ' 모집 중'}',
                      style: muted,
                    ),
                  ],
                ),
              ),
              _Headcount(meetup: meetup),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(Icons.schedule_rounded, size: 16, color: scheme.primary),
              const SizedBox(width: 6),
              Expanded(child: Text(meetup.meetAt, style: textTheme.bodyMedium)),
            ],
          ),
          if (meetup.note.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(meetup.note, style: muted),
          ],
          const SizedBox(height: 10),
          Align(alignment: Alignment.centerRight, child: action),
        ],
      ),
    );
  }
}

/// 인원 점. 채워진 만큼 주황.
class _Headcount extends StatelessWidget {
  const _Headcount({required this.meetup});

  final Meetup meetup;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < meetup.capacity; i++)
          Padding(
            padding: const EdgeInsets.only(left: 3),
            child: Icon(
              Icons.person_rounded,
              size: 18,
              color: i < meetup.memberCount
                  ? scheme.primary
                  : scheme.outlineVariant,
            ),
          ),
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.nickname, this.url});

  final String nickname;
  final String? url;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initial = nickname.trim().isEmpty
        ? '?'
        : nickname.trim().characters.first;
    return Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        shape: BoxShape.circle,
        image: url == null || url!.isEmpty
            ? null
            : DecorationImage(image: NetworkImage(url!), fit: BoxFit.cover),
      ),
      child: url == null || url!.isEmpty
          ? Text(
              initial,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(color: scheme.primary),
            )
          : null,
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Column(
        children: [
          Icon(Icons.emoji_people_rounded, size: 36, color: scheme.outline),
          const SizedBox(height: 10),
          Text('첫 모집 글을 올려보세요', style: textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            '혼자 가기 애매했다면, 오늘 같이 갈 사람을 찾아보세요.',
            textAlign: TextAlign.center,
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 48),
    child: Center(
      child: SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(strokeWidth: 2.4),
      ),
    ),
  );
}

class _LoadFailed extends StatelessWidget {
  const _LoadFailed({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Text(message, style: textTheme.titleSmall),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: onRetry,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
            child: const Text('다시 시도'),
          ),
        ],
      ),
    );
  }
}
