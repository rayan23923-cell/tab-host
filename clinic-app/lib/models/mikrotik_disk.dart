class MikrotikDisk {
  final String id;
  final String slot;
  final String label;
  final int size;
  final int free;
  final String status;

  MikrotikDisk({
    required this.id,
    required this.slot,
    required this.label,
    required this.size,
    required this.free,
    required this.status,
  });

  factory MikrotikDisk.fromMap(Map<String, dynamic> map) {
    return MikrotikDisk(
      id: map['.id'] ?? '',
      slot: map['slot'] ?? 'unknown',
      label: map['label'] ?? '',
      size: int.tryParse(map['size'] ?? '0') ?? 0,
      free: int.tryParse(map['free'] ?? '0') ?? 0,
      status: map['status'] ?? 'unknown',
    );
  }
}
