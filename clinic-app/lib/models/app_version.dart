class AppVersion {
  final String version;          // e.g., "1.2.3"
  final int buildNumber;          // e.g., 123
  final String downloadUrl;       // Google Drive direct download link
  final String releaseNotes;      // What's new
  final DateTime releaseDate;
  final int fileSizeBytes;
  final String platform;          // "windows", "android", etc.
  final bool isMandatory;         // Force update?
  final String checksum;          // SHA256 for verification

  AppVersion({
    required this.version,
    required this.buildNumber,
    required this.downloadUrl,
    required this.releaseNotes,
    required this.releaseDate,
    required this.fileSizeBytes,
    required this.platform,
    this.isMandatory = false,
    required this.checksum,
  });

  AppVersion copyWith({String? releaseNotes, bool? isMandatory}) => AppVersion(
        version: version,
        buildNumber: buildNumber,
        downloadUrl: downloadUrl,
        releaseNotes: releaseNotes ?? this.releaseNotes,
        releaseDate: releaseDate,
        fileSizeBytes: fileSizeBytes,
        platform: platform,
        isMandatory: isMandatory ?? this.isMandatory,
        checksum: checksum,
      );

  // Convert to JSON for Firebase
  Map<String, dynamic> toJson() => {
    'version': version,
    'buildNumber': buildNumber,
    'downloadUrl': downloadUrl,
    'releaseNotes': releaseNotes,
    'releaseDate': releaseDate.toIso8601String(),
    'fileSizeBytes': fileSizeBytes,
    'platform': platform,
    'isMandatory': isMandatory,
    'checksum': checksum,
  };

  // Create from Firebase JSON
  factory AppVersion.fromJson(Map<String, dynamic> json) => AppVersion(
    version: json['version'] ?? '',
    buildNumber: json['buildNumber'] ?? 0,
    downloadUrl: json['downloadUrl'] ?? '',
    releaseNotes: json['releaseNotes'] ?? '',
    releaseDate: json['releaseDate'] != null 
      ? DateTime.parse(json['releaseDate']) 
      : DateTime.now(),
    fileSizeBytes: json['fileSizeBytes'] ?? 0,
    platform: json['platform'] ?? 'windows',
    isMandatory: json['isMandatory'] ?? false,
    checksum: json['checksum'] ?? '',
  );

  // Compare versions (returns true if this version is newer than other)
  bool isNewerThan(String otherVersion, int otherBuildNumber) {
    // First compare build numbers (more reliable)
    if (buildNumber > otherBuildNumber) return true;
    if (buildNumber < otherBuildNumber) return false;
    
    // If build numbers are equal, compare version strings
    return _compareVersionStrings(version, otherVersion) > 0;
  }

  // Helper to compare version strings (e.g., "1.2.3" vs "1.2.2")
  static int _compareVersionStrings(String v1, String v2) {
    final parts1 = v1.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final parts2 = v2.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    
    final maxLength = parts1.length > parts2.length ? parts1.length : parts2.length;
    
    for (int i = 0; i < maxLength; i++) {
      final p1 = i < parts1.length ? parts1[i] : 0;
      final p2 = i < parts2.length ? parts2[i] : 0;
      
      if (p1 > p2) return 1;
      if (p1 < p2) return -1;
    }
    
    return 0;
  }

  // Format file size for display
  String get formattedFileSize {
    if (fileSizeBytes < 1024) return '$fileSizeBytes B';
    if (fileSizeBytes < 1024 * 1024) return '${(fileSizeBytes / 1024).toStringAsFixed(1)} KB';
    if (fileSizeBytes < 1024 * 1024 * 1024) return '${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(fileSizeBytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}
