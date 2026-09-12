class HotspotUser {
  final String id;
  final String name;
  final String? password;
  final String? profile;
  final String? server;
  final String? comment;
  final bool disabled;
  final String? limitUptime;
  final String? limitBytesTotal;

  HotspotUser({
    required this.id,
    required this.name,
    this.password,
    this.profile,
    this.server,
    this.comment,
    this.disabled = false,
    this.limitUptime,
    this.limitBytesTotal,
  });

  factory HotspotUser.fromMap(Map<String, String> map) {
    return HotspotUser(
      id: map['.id'] ?? '',
      name: map['name'] ?? '',
      password: map['password'],
      profile: map['profile'],
      server: map['server'],
      comment: map['comment'],
      disabled: map['disabled'] == 'true',
      limitUptime: map['limit-uptime'],
      limitBytesTotal: map['limit-bytes-total'],
    );
  }
}
