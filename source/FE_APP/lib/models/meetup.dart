/// 동행 모집 글 하나. 콘텐츠 하나에 여러 개가 붙을 수 있다.
class Meetup {
  const Meetup({
    required this.id,
    required this.hostNickname,
    required this.capacity,
    required this.memberCount,
    required this.members,
    required this.meetAt,
    required this.note,
    required this.endDate,
    required this.createdAt,
    this.hostProfileImageUrl,
    this.mine = false,
    this.joined = false,
    this.full = false,
  });

  final String id;
  final String hostNickname;
  final String? hostProfileImageUrl;

  /// 모집 인원(올린 사람 포함). 2~4.
  final int capacity;
  final int memberCount;
  final List<MeetupMember> members;

  /// 만날 시간·장소 한 줄. 예: `18:30 정문 앞`
  final String meetAt;

  /// 한마디. 비어 있을 수 있다.
  final String note;

  /// 이 날이 지나면 목록에서 사라진다.
  final DateTime endDate;
  final DateTime createdAt;

  /// 내가 올린 글인지 / 참여 중인지 / 인원이 다 찼는지.
  final bool mine;
  final bool joined;
  final bool full;

  String get headcountLabel => '$memberCount/$capacity명';

  static Meetup? tryParse(Map<String, Object?> json) {
    final id = json['id'];
    final capacity = json['capacity'];
    final memberCount = json['memberCount'];
    final createdAt = DateTime.tryParse(json['createdAt'] as String? ?? '');
    final endDate = DateTime.tryParse(json['endDate'] as String? ?? '');
    if (id is! String ||
        capacity is! num ||
        memberCount is! num ||
        createdAt == null ||
        endDate == null) {
      return null;
    }
    return Meetup(
      id: id,
      hostNickname: (json['hostNickname'] as String?) ?? '익명',
      hostProfileImageUrl: json['hostProfileImageUrl'] as String?,
      capacity: capacity.toInt(),
      memberCount: memberCount.toInt(),
      members: [
        for (final value in (json['members'] as List<Object?>? ?? const []))
          if (value is Map)
            MeetupMember(
              nickname: (value['nickname'] as String?) ?? '익명',
              profileImageUrl: value['profileImageUrl'] as String?,
              mine: value['mine'] == true,
            ),
      ],
      meetAt: (json['meetAt'] as String?) ?? '',
      note: (json['note'] as String?) ?? '',
      endDate: endDate,
      createdAt: createdAt.toLocal(),
      mine: json['mine'] == true,
      joined: json['joined'] == true,
      full: json['full'] == true,
    );
  }
}

class MeetupMember {
  const MeetupMember({
    required this.nickname,
    this.profileImageUrl,
    this.mine = false,
  });

  final String nickname;
  final String? profileImageUrl;
  final bool mine;
}

/// 한 콘텐츠의 모집 글 목록.
class MeetupList {
  const MeetupList({required this.items, required this.count});

  const MeetupList.empty() : items = const [], count = 0;

  final List<Meetup> items;
  final int count;

  /// 내가 올렸거나 참여 중인 글.
  Meetup? get mine {
    for (final item in items) {
      if (item.joined) return item;
    }
    return null;
  }

  factory MeetupList.fromJson(Map<String, Object?> json) {
    final items = <Meetup>[];
    for (final value in (json['items'] as List<Object?>? ?? const [])) {
      if (value is! Map) continue;
      final parsed = Meetup.tryParse(value.cast<String, Object?>());
      if (parsed != null) items.add(parsed);
    }
    return MeetupList(
      items: items,
      count: (json['count'] as num?)?.toInt() ?? items.length,
    );
  }
}

/// 방 안 대화 한 줄.
class MeetupMessage {
  const MeetupMessage({
    required this.id,
    required this.nickname,
    required this.body,
    required this.createdAt,
    this.mine = false,
  });

  final String id;
  final String nickname;
  final String body;
  final DateTime createdAt;
  final bool mine;

  static MeetupMessage? tryParse(Map<String, Object?> json) {
    final id = json['id'];
    final createdAt = DateTime.tryParse(json['createdAt'] as String? ?? '');
    if (id is! String || createdAt == null) return null;
    return MeetupMessage(
      id: id,
      nickname: (json['nickname'] as String?) ?? '익명',
      body: (json['body'] as String?) ?? '',
      createdAt: createdAt.toLocal(),
      mine: json['mine'] == true,
    );
  }
}

/// 한 번 당겨 온 대화 묶음. [serverTime] 을 다음 요청의 after 로 넘긴다.
class MeetupMessagePage {
  const MeetupMessagePage({
    required this.items,
    required this.serverTime,
    required this.memberCount,
  });

  final List<MeetupMessage> items;
  final String serverTime;
  final int memberCount;

  factory MeetupMessagePage.fromJson(Map<String, Object?> json) {
    final items = <MeetupMessage>[];
    for (final value in (json['items'] as List<Object?>? ?? const [])) {
      if (value is! Map) continue;
      final parsed = MeetupMessage.tryParse(value.cast<String, Object?>());
      if (parsed != null) items.add(parsed);
    }
    return MeetupMessagePage(
      items: items,
      serverTime:
          (json['serverTime'] as String?) ??
          DateTime.now().toUtc().toIso8601String(),
      memberCount: (json['memberCount'] as num?)?.toInt() ?? 0,
    );
  }
}
