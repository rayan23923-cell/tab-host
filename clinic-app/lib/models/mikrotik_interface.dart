class MikrotikInterface {
  final String id;
  final String name;
  final String type;
  final bool running;
  final bool disabled;
  final String? comment;

  MikrotikInterface({
    required this.id,
    required this.name,
    required this.type,
    required this.running,
    required this.disabled,
    this.comment,
  });

  factory MikrotikInterface.fromMap(Map<String, dynamic> map) {
    return MikrotikInterface(
      id: map['.id'] ?? '',
      name: map['name'] ?? 'unknown',
      type: map['type'] ?? 'unknown',
      running: map['running'] == 'true',
      disabled: map['disabled'] == 'true',
      comment: map['comment'],
    );
  }
}
