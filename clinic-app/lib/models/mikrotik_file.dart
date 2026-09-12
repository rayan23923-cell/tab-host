class MikrotikFile {
  final String id;
  final String name;
  final String type;
  final int size;
  final String creationTime;

  MikrotikFile({
    required this.id,
    required this.name,
    required this.type,
    required this.size,
    required this.creationTime,
  });

  factory MikrotikFile.fromMap(Map<String, dynamic> map) {
    return MikrotikFile(
      id: map['.id'] ?? '',
      name: map['name'] ?? 'unknown',
      type: map['type'] ?? 'unknown',
      size: int.tryParse(map['size'] ?? '0') ?? 0,
      creationTime: map['creation-time'] ?? '',
    );
  }
}
