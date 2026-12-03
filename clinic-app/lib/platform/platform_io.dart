import 'dart:io' as io;

bool get isAndroid => io.Platform.isAndroid;
bool get isIOS => io.Platform.isIOS;
bool get isWindows => io.Platform.isWindows;
bool get isMacOS => io.Platform.isMacOS;
bool get isLinux => io.Platform.isLinux;
String get operatingSystem => io.Platform.operatingSystem;
String get resolvedExecutable => io.Platform.resolvedExecutable;
