class MikrotikSystemUser {
  final String id;
  final String name;
  final String group; // 'full', 'read', 'write', etc.
  final String? lastLogged;
  
  MikrotikSystemUser({
    required this.id,
    required this.name,
    required this.group,
    this.lastLogged,
  });

  factory MikrotikSystemUser.fromMap(Map<String, String> map) {
    return MikrotikSystemUser(
      id: map['.id'] ?? '',
      name: map['name'] ?? '',
      group: map['group'] ?? 'read',
      lastLogged: map['last-logged-in'],
    );
  }
}
