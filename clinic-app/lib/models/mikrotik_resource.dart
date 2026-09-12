class MikrotikResource {
  final String uptime;
  final String version;
  final String boardName;
  final String cpu;
  final int cpuCount;
  final int cpuFrequency;
  final double cpuLoad;
  final int totalMemory;
  final int freeMemory;
  final int totalHdd;
  final int freeHdd;

  MikrotikResource({
    required this.uptime,
    required this.version,
    required this.boardName,
    required this.cpu,
    required this.cpuCount,
    required this.cpuFrequency,
    required this.cpuLoad,
    required this.totalMemory,
    required this.freeMemory,
    required this.totalHdd,
    required this.freeHdd,
  });

  factory MikrotikResource.fromMap(Map<String, dynamic> map) {
    return MikrotikResource(
      uptime: map['uptime'] ?? '',
      version: map['version'] ?? '',
      boardName: map['board-name'] ?? '',
      cpu: map['cpu'] ?? '',
      cpuCount: int.tryParse(map['cpu-count'] ?? '1') ?? 1,
      cpuFrequency: int.tryParse(map['cpu-frequency'] ?? '0') ?? 0,
      cpuLoad: double.tryParse((map['cpu-load'] ?? '0').replaceAll('%', '')) ?? 0,
      totalMemory: int.tryParse(map['total-memory'] ?? map['total-mem'] ?? '0') ?? 0,
      freeMemory: int.tryParse(map['free-memory'] ?? map['free-mem'] ?? '0') ?? 0,
      totalHdd: int.tryParse(map['total-hdd-space'] ?? map['total-hdd'] ?? '0') ?? 0,
      freeHdd: int.tryParse(map['free-hdd-space'] ?? map['free-hdd'] ?? '0') ?? 0,
    );
  }
}
