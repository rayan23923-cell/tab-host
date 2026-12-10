import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/queue_item.dart';
import '../models/queue_window.dart';
import '../services/remote_sync_service.dart';
import '../services/realtime_service.dart';
import '../services/clinic_system_api_service.dart';
import '../models/clinic_user.dart';
import '../models/remote_command.dart';
import 'dart:async';
import '../services/local_db_service.dart';
import 'dart:io' hide Platform;
import '../platform/platform.dart';
import 'package:path_provider/path_provider.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/native_tts_service.dart';

class QueueProvider with ChangeNotifier {
  List<QueueItem> _queue = [];
  List<QueueItem> _history = [];
  List<QueueWindow> _windows = [];
  bool _isLoading = true;
  bool _hasMore = true;
  ClinicUser? _currentUser;
  /// Which window's standalone TV display to show; null = shared/all-windows mode.
  String? _tvDisplayWindowId;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _isInitialized = false; // Trigger re-init
      initialize();
    }
  }

  void updateSettingsFromClinic({
    required int repeatCount,
    required String voiceGender,
    required String ringtone,
    required bool speakPatientName,
    required String announcePrefix,
    required String announceSuffix,
  }) {
    // Only update if changed to avoid redundant notifyListeners if possible
    _repeatCount = repeatCount;
    _voiceGender = voiceGender;
    _ringtone = ringtone;
    _speakPatientName = speakPatientName;
    _announcePrefix = announcePrefix;
    _announceSuffix = announceSuffix;
    notifyListeners();
  }
  
  // Settings
  int _repeatCount = 1;
  String _voiceGender = 'female'; // 'male' or 'female'
  String _selectedVoice = ''; // Specific voice name
  String _ringtone = 'none'; // 'none', 'ding', 'chime', 'bell'
  bool _speakPatientName = true;
  String _announcePrefix = '';
  String _announceSuffix = '';
  String _selectedTtsEngine = ''; // Manual engine override
  bool _sendAudioData = false; // Send audio file instead of text

  
  // Remote Control
  final RemoteSyncService _remoteService = RemoteSyncService();
  bool _isReceiverMode = false;
  String _remoteReceiverIp = '';
  bool _speakLocally = true;
  String _deviceName = 'Device ${DateTime.now().millisecondsSinceEpoch % 1000}';
  double _remoteVolume = 1.0;
  int _backgroundColor = 0xFF2196F3; // Default Blue
  bool _isWaitingMode = false;
  QueueItem? _currentAnnouncing;
  
  Map<String, RemoteDevice> _discoveredDevices = {};
  StreamSubscription? _remoteCommandSub;
  StreamSubscription? _cloudSub;
  Timer? _reconnectTimer;
  bool _isInitialized = false;
  bool _isInitializing = false;
  bool get isInitialized => _isInitialized;
  
  final ClinicSystemApiService _api = ClinicSystemApiService();
  final LocalDbService _dbService = LocalDbService();
  // The socket itself is opened/closed by MessageProvider (present for every logged-in session,
  // see main.dart) — this just adds another listener on the same shared connection.
  final RealtimeService _realtime = RealtimeService();
  
  // Callback for UI to trigger TTS
  void Function(String id, String name, int number, int repeatCount)? onRemoteAnnounce;
  void Function(double volume)? onVolumeChanged;

  List<QueueItem> get queue => _queue;
  List<QueueItem> get history => _history;
  List<QueueWindow> get windows => _windows;
  String? get tvDisplayWindowId => _tvDisplayWindowId;
  bool get isLoading => _isLoading;
  bool get hasMore => _hasMore;
  int get repeatCount => _repeatCount;
  String get voiceGender => _voiceGender;
  String get selectedVoice => _selectedVoice;
  String get ringtone => _ringtone;
  bool get speakPatientName => _speakPatientName;
  String get announcePrefix => _announcePrefix;
  String get announceSuffix => _announceSuffix;
  String get selectedTtsEngine => _selectedTtsEngine;
  bool get sendAudioData => _sendAudioData;
  int get receiverColor => _backgroundColor; // Alias for TvSetupScreen



  QueueProvider() {
    // Moved to initialize()
  }

  Future<void> initialize() async {
    if (_isInitialized || _isInitializing) return;
    _isInitializing = true;
    
    try {
      debugPrint('QueueProvider: Initializing (Guarded)...');
      await _loadData();
      _initRemoteListeners();
      // Cloud listener init moved to initialize()
      _initCloudListener();
      _startReconnectTimer();
      
      // BACKGROUND heavy initialization tasks
      // fetchInitialQueue involves a network call to clinic-system
      fetchInitialQueue().catchError((e) => debugPrint('QueueProvider: Background fetch error: $e'));
      
      // Clean up audio files older than 12 hours
      unawaited(() async {
        try {
          await _dbService.clearOldCache(hours: 12);
          await _dbService.cleanupOrphanedFiles();
        } catch (dbError) {
          debugPrint('QueueProvider: DB Cleanup error (suppressed): $dbError');
        }
      }());
      
      _isInitialized = true;
      debugPrint('QueueProvider: Initialized successfully');
    } catch (e) {
      debugPrint('QueueProvider: Initialization error (suppressed): $e');
    } finally {
      _isInitializing = false;
    }
  }

  /// clinic-system's `/realtime` WebSocket (see `RealtimeService`) pushes a bare
  /// `{"type": "queue_updated"}` signal whenever any device creates, calls, or deletes a queue
  /// entry — `GET /clinics/{id}/queue` has no pagination and always returns the whole clinic's
  /// list anyway, so a full re-fetch on that signal is simplest and keeps this in sync with other
  /// devices without polling. Unrelated to the LAN `RemoteSyncService` broadcast
  /// (`RemoteCommandType.syncQueue`), which is only for the TV/receiver announcement flow.
  void _initCloudListener() {
    _cloudSub?.cancel();
    _cloudSub = _realtime.events.listen((event) {
      if (event['type'] == 'queue_updated') _fetchQueue();
      if (event['type'] == 'queue_called') _onServerCall(event);
    });
  }

  /// When an announcement for the same ticket was last made on this device, keyed by
  /// "number|name" — a call can reach a receiver twice (the server's `queue_called` push and the
  /// LAN RemoteSyncService command), and should only be spoken once.
  final Map<String, DateTime> _recentAnnouncements = {};

  /// Records an announcement being made; false if the same ticket was already announced in the
  /// last few seconds (the call is then a duplicate arriving by the other path).
  bool noteAnnouncement(String name, int number, {bool force = false}) {
    final now = DateTime.now();
    _recentAnnouncements.removeWhere((_, at) => now.difference(at) > const Duration(seconds: 20));
    final key = '$number|$name';
    final last = _recentAnnouncements[key];
    _recentAnnouncements[key] = now;
    if (force) return true;
    return last == null || now.difference(last) > const Duration(seconds: 8);
  }

  /// clinic-system pushes `queue_called` whenever any device calls a ticket (see QueueRoutes.kt).
  /// A device set to "receive announcements" — the waiting-room TV, a tablet, or a browser —
  /// speaks it and shows it full screen. This needs no LAN pairing, so it is how the browser
  /// version receives calls.
  void _onServerCall(Map<String, dynamic> event) {
    if (!_isReceiverMode) return;
    final name = (event['patientName'] as String?) ?? '';
    final number = (event['sequenceNumber'] as num?)?.toInt();
    if (number == null) return;
    final entryId = (event['entryId'] as String?) ?? 'remote';
    if (!noteAnnouncement(name, number)) return;

    final index = _queue.indexWhere((q) => q.id == entryId);
    if (index != -1) _queue[index].isCalled = true;
    _currentAnnouncing = index != -1
        ? _queue[index]
        : QueueItem(id: entryId, patientName: name, serviceType: '', timestamp: DateTime.now(), sequenceNumber: number);
    _isWaitingMode = true;
    notifyListeners();
    onRemoteAnnounce?.call(entryId, name, number, _repeatCount);
  }

  Future<void> fetchInitialQueue() async {
    if (_isLoading && _queue.isNotEmpty) return;
    _isLoading = true;
    _hasMore = true;
    notifyListeners();

    await _fetchQueue();
  }

  Future<void> fetchMore() async {
    if (_isLoading || !_hasMore) return;
    _isLoading = true;
    notifyListeners();

    await _fetchQueue();
  }

  /// clinic-system's `GET /clinics/{id}/queue` returns the whole clinic's
  /// queue in one call — no cursor-based pagination yet (unlike the
  /// Firestore query this replaces) — so this always fetches everything and
  /// marks the list complete; a later `fetchMore` call is therefore a
  /// harmless no-op.
  Future<void> _fetchQueue() async {
    try {
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      if (!_api.isLoggedIn) {
        debugPrint('QueueProvider: Skipping fetch (not logged in to clinic-system)');
        _hasMore = false;
        return;
      }

      final raw = await _api.listQueueEntries(clinicId);
      _queue = raw.map((item) => QueueItem.fromJson(ClinicSystemApiService.queueEntryResponseToJson(item))).toList();
      _queue.sort((a, b) => a.sequenceNumber.compareTo(b.sequenceNumber));

      final rawWindows = await _api.listQueueWindows(clinicId);
      _windows = rawWindows.map((item) => QueueWindow.fromJson(ClinicSystemApiService.queueWindowResponseToJson(item))).toList();
      _windows.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

      _hasMore = false;
      await _saveHistory();
    } catch (e) {
      debugPrint('Error fetching queue: $e');
      _hasMore = false; // Prevent infinite loading in UI on error
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void _startReconnectTimer() {
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer.periodic(const Duration(seconds: 15), (timer) {
      if (!_isReceiverMode && !_remoteService.isConnectedToReceiver && _remoteReceiverIp.isNotEmpty) {
        _remoteService.connectToReceiver(_remoteReceiverIp).catchError((e) => null);
      }
    });
  }

  void _initRemoteListeners() {
    _remoteCommandSub = _remoteService.onCommandReceived.listen((command) async {
      if (command.type == RemoteCommandType.announce) {
        final name = command.data['name'] as String;
        final number = command.data['number'] as int;
        final repeatCount = command.data['repeatCount'] as int? ?? 1;
        
        // Update local state for fullscreen display
        _currentAnnouncing = QueueItem(
          id: 'remote', 
          patientName: name, 
          serviceType: '', 
          timestamp: DateTime.now(), 
          sequenceNumber: number
        );
        _isWaitingMode = true;
        notifyListeners();
        
        if (noteAnnouncement(name, number)) onRemoteAnnounce?.call('remote', name, number, repeatCount);
      } else if (command.type == RemoteCommandType.volume) {
        final volume = (command.data['level'] as num).toDouble();
        onVolumeChanged?.call(volume);
      } else if (command.type == RemoteCommandType.syncQueue) {
        final List<dynamic> queueData = command.data['queue'];
        _queue = queueData.map((item) => QueueItem.fromJson(item)).toList();
        final List<dynamic>? windowsData = command.data['windows'];
        if (windowsData != null) {
          _windows = windowsData.map((item) => QueueWindow.fromJson(item)).toList();
        }
        _saveHistory();
        notifyListeners();
      } else if (command.type == RemoteCommandType.standby) {
        _isWaitingMode = command.data['waiting'] as bool;
        if (!_isWaitingMode) _currentAnnouncing = null;
        notifyListeners();
      } else if (command.type == RemoteCommandType.color) {
        _backgroundColor = command.data['color'] as int;
        notifyListeners();
      } else if (command.type == RemoteCommandType.discovery) {
        final ip = command.data['ip'] as String;
        final name = command.data['name'] as String;
        final isRec = command.data['isReceiver'] as bool;
        
        // Don't discover yourself
        getLocalIp().then((myIp) {
          if (ip == myIp) return;
          
          _discoveredDevices[ip] = RemoteDevice(
            name: name,
            ip: ip,
            isReceiver: isRec,
            lastSeen: DateTime.now(),
          );
          
          // Clean up old entries (more than 10 seconds silent)
          final now = DateTime.now();
          _discoveredDevices.removeWhere((key, value) => 
              now.difference(value.lastSeen).inSeconds > 10);
              
          notifyListeners();
        });
      } else if (command.type == RemoteCommandType.audioAnnounce) {
        final id = command.data['id'] as String;
        final name = command.data['name'] as String;
        final number = command.data['number'] as int;
        final base64Audio = command.data['audio'] as String;
        final repeatCount = command.data['repeatCount'] as int? ?? 1;
        
        QueueItem? itemToPlay;

        // Find existing item in queue to attach audio
        final index = _queue.indexWhere((q) => q.id == id);
        if (index != -1) {
          _queue[index].base64Audio = base64Audio;
          itemToPlay = _queue[index];
        } else {
          itemToPlay = QueueItem(
            id: id, 
            patientName: name, 
            serviceType: '', 
            timestamp: DateTime.now(), 
            sequenceNumber: number,
            base64Audio: base64Audio
          );
        }

        _currentAnnouncing = itemToPlay;
        // Save to both database and file storage on receiver
        await _dbService.saveAudio(itemToPlay, saveToFile: true);
        
        _isWaitingMode = true;
        notifyListeners();

        // Try to play from file first (more reliable on TV), fallback to memory
        final filePath = await _dbService.getAudioFilePath(itemToPlay.id);
        if (filePath != null) {
          _playAudioFile(filePath, repeatCount);
        } else {
          _playBase64Audio(base64Audio, repeatCount);
        }
      }
    }, onError: (e) => debugPrint('QueueProvider: Remote command stream error: $e'));
  }

  Future<void> _playAudioFile(String path, int count) async {
    try {
      debugPrint("Playing audio from file: $path (Repeat: $count)");
      final player = AudioPlayer();
      await player.setVolume(_remoteVolume);
      
      for (int i = 0; i < count; i++) {
        await player.play(DeviceFileSource(path));
        // We need to wait for completion before repeating
        await player.onPlayerComplete.first;
        if (i < count - 1) {
          await Future.delayed(const Duration(seconds: 2));
        }
      }
    } catch (e) {
      debugPrint("Error playing audio file: $e");
    }
  }

  Future<void> _playBase64Audio(String base64Data, int count) async {
    try {
      final bytes = base64Decode(base64Data);
      debugPrint("Streaming remote audio: ${bytes.length} bytes (Repeat: $count)");
      
      final player = AudioPlayer();
      await player.setVolume(_remoteVolume);
      
      for (int i = 0; i < count; i++) {
        await player.play(BytesSource(bytes));
        await player.onPlayerComplete.first;
        if (i < count - 1) {
          await Future.delayed(const Duration(seconds: 2));
        }
      }
    } catch (e) {
      debugPrint("Error streaming remote audio: $e");
    }
  }

  Future<void> playSavedAudio(QueueItem item) async {
    if (kIsWeb) {
      // No stored audio files in a browser: speak it again live (QueueScreen's TTS).
      onRemoteAnnounce?.call(item.id, item.patientName, item.sequenceNumber, 1);
      return;
    }
    try {
      String? audioData = item.base64Audio;
      // If it's not in memory, check SQLite
      if (audioData == null) {
        audioData = await _dbService.getAudio(item.id);
        // Also update the item in memory if found
        if (audioData != null) item.base64Audio = audioData;
      }

      // Fallback: Synthesize if still missing
      if (audioData == null) {
        debugPrint("Audio not found for ${item.patientName}, synthesizing on-demand...");
        // Construct announce text similar to QueueScreen logic
        String announceText = "تذكرة رقم ${item.sequenceNumber} ";
        if (_announcePrefix.isNotEmpty) announceText += "$_announcePrefix ";
        announceText += item.patientName;
        if (_announceSuffix.isNotEmpty) announceText += " $_announceSuffix";

        audioData = await _synthesizeAudio(announceText);
        
        if (audioData != null) {
            item.base64Audio = audioData;
            _dbService.saveAudio(item);
        }
      }

      if (audioData != null) {
        await _playBase64Audio(audioData, 1);
      } else {
        debugPrint("No saved audio found for patient: ${item.patientName}");
      }
    } catch (e) {
      debugPrint("Error replaying saved audio: $e");
    }
  }

  Future<void> _cleanupAudioFiles(Directory tempDir) async {
    try {
      final list = tempDir.listSync();
      for (var f in list) {
        if (f is File && f.path.contains('announce_') && f.path.endsWith('.mp3')) {
          final age = DateTime.now().difference(f.lastModifiedSync());
          if (age.inMinutes > 5) await f.delete();
        }
      }
    } catch (_) {}
  }
  
  /// Pulls clinic-system's full queue (server truth) and pushes up any entry
  /// this app has locally that the server doesn't know about yet.
  Future<String> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') {
      debugPrint('QueueProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    _isLoading = true;
    notifyListeners();
    int pulled = 0;
    int pushed = 0;

    try {
      final raw = await _api.listQueueEntries(clinicId);
      final Set<String> serverIds = {};

      for (var item in raw) {
         final serverQueueItem = QueueItem.fromJson(ClinicSystemApiService.queueEntryResponseToJson(item));
         serverIds.add(serverQueueItem.id);

         final index = _queue.indexWhere((q) => q.id == serverQueueItem.id);
         if (index == -1) {
           _queue.add(serverQueueItem);
           pulled++;
         } else {
           _queue[index] = serverQueueItem;
         }
      }

      _queue.sort((a, b) => a.sequenceNumber.compareTo(b.sequenceNumber));
      await _saveHistory();

      for (var q in _queue) {
        if (!serverIds.contains(q.id)) {
          final queueItemToSync = q.clinicId.isEmpty ? q.copyWith(clinicId: clinicId) : q;
          try {
            await _api.createQueueEntry(clinicId: clinicId, queueItemJson: queueItemToSync.toJson());
            pushed++;
          } catch (e) {
            debugPrint('QueueProvider: push failed for ${q.id}: $e');
          }
        }
      }

    } catch (e) {
      debugPrint('Bidirectional Cloud Sync Error (Queue): $e');
      _isLoading = false;
      notifyListeners();
      return 'Sync Error: $e';
    }

    _isLoading = false;
    notifyListeners();
    return 'Queue Synced: pulled $pulled, pushed $pushed';
  }

  Future<void> reloadData() async {
    await _loadData();
  }

  Future<void> _loadData() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    debugPrint('QueueProvider: _loadData started for $clinicId');
    final prefs = await SharedPreferences.getInstance();
    debugPrint('QueueProvider: SharedPreferences loaded');
    
    // Load Queue
    final String? queueData = prefs.getString('patient_queue_$clinicId');
    if (queueData != null) {
      final List<dynamic> decoded = jsonDecode(queueData);
      _queue = decoded.map((item) => QueueItem.fromJson(item)).toList();
    } else {
      _queue = [];
    }
    debugPrint('QueueProvider: Queue loaded (${_queue.length} items)');

    final String? historyData = prefs.getString('patient_queue_history_$clinicId');
    if (historyData != null) {
      final List<dynamic> decoded = jsonDecode(historyData);
      _history = decoded.map((item) => QueueItem.fromJson(item)).toList();
    } else {
      _history = [];
    }

    // Load Settings
    _repeatCount = prefs.getInt('queue_repeat_count') ?? 1;
    _voiceGender = prefs.getString('queue_voice_gender') ?? 'female';
    _selectedVoice = prefs.getString('queue_selected_voice') ?? '';
    _ringtone = prefs.getString('queue_ringtone') ?? 'none';
    _isReceiverMode = prefs.getBool('queue_is_receiver') ?? false;
    _remoteReceiverIp = prefs.getString('queue_receiver_ip') ?? '';
    _speakLocally = prefs.getBool('queue_speak_locally') ?? true;
    _deviceName = prefs.getString('queue_device_name') ?? 'Clinic Device';
    _backgroundColor = prefs.getInt('queue_bg_color') ?? 0xFF2196F3;
    _speakPatientName = prefs.getBool('queue_speak_patient_name') ?? true;
    _announcePrefix = prefs.getString('queue_announce_prefix') ?? '';
    _announceSuffix = prefs.getString('queue_announce_suffix') ?? '';
    _selectedTtsEngine = prefs.getString('queue_selected_tts_engine') ?? '';
    _sendAudioData = prefs.getBool('queue_send_audio_data') ?? false;
    final tvDisplayWindowId = prefs.getString('queue_tv_display_window_id');
    _tvDisplayWindowId = (tvDisplayWindowId == null || tvDisplayWindowId.isEmpty) ? null : tvDisplayWindowId;

    debugPrint('QueueProvider: Settings loaded. ReceiverMode: $_isReceiverMode');

    // The LAN receiver link (RemoteSyncService) uses raw sockets a browser doesn't have; the web
    // version gets calls from the server's realtime socket instead (see _onServerCall).
    if (!kIsWeb) {
      if (_isReceiverMode) {
        await _remoteService.startServer();
      } else if (_remoteReceiverIp.isNotEmpty) {
        _remoteService.connectToReceiver(_remoteReceiverIp).catchError((e) {
          debugPrint('Auto-connect to receiver failed: $e');
        });
      }

      debugPrint('QueueProvider: Starting discovery...');
      // Start discovery (now Windows-safe with try-catch in RemoteSyncService)
      await _remoteService.startDiscovery(_deviceName, _isReceiverMode);
      debugPrint('QueueProvider: Discovery started');
    }

    _isLoading = false;
    notifyListeners();
  }

  Future<void> updateSettings({
    int? repeatCount, 
    String? voiceGender, 
    String? selectedVoice, 
    String? ringtone, 
    bool? speakPatientName,
    String? announcePrefix,
    String? announceSuffix,
    String? selectedTtsEngine,
    int? receiverColor,
    bool? isWaitingMode,
    bool? sendAudioData,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (repeatCount != null) {
      _repeatCount = repeatCount;
      await prefs.setInt('queue_repeat_count', repeatCount);
    }
    if (voiceGender != null) {
      _voiceGender = voiceGender;
      await prefs.setString('queue_voice_gender', voiceGender);
    }
    if (selectedVoice != null) {
      _selectedVoice = selectedVoice;
      await prefs.setString('queue_selected_voice', selectedVoice);
    }
    if (ringtone != null) {
      _ringtone = ringtone;
      await prefs.setString('queue_ringtone', ringtone);
    }
    if (speakPatientName != null) {
      _speakPatientName = speakPatientName;
      await prefs.setBool('queue_speak_patient_name', speakPatientName);
    }
    if (announcePrefix != null) {
      _announcePrefix = announcePrefix;
      await prefs.setString('queue_announce_prefix', announcePrefix);
    }
    if (announceSuffix != null) {
      _announceSuffix = announceSuffix;
      await prefs.setString('queue_announce_suffix', announceSuffix);
    }
    if (selectedTtsEngine != null) {
      _selectedTtsEngine = selectedTtsEngine;
      await prefs.setString('queue_selected_tts_engine', selectedTtsEngine);
    }
    if (receiverColor != null) {
      await setBackgroundColor(receiverColor);
    }
    if (isWaitingMode != null) {
      await setReceiverWaiting(isWaitingMode);
    }
    if (sendAudioData != null) {
      _sendAudioData = sendAudioData;
      await prefs.setBool('queue_send_audio_data', sendAudioData);
    }
    notifyListeners();
  }

  Future<void> setTvDisplayWindowId(String? windowId) async {
    _tvDisplayWindowId = windowId;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('queue_tv_display_window_id', windowId ?? '');
    notifyListeners();
  }

  Future<void> _saveHistory() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final prefs = await SharedPreferences.getInstance();
    final String encoded = jsonEncode(_queue.map((item) => item.toJson()).toList());
    await prefs.setString('patient_queue_$clinicId', encoded);
    
    final String encodedHistory = jsonEncode(_history.map((item) => item.toJson()).toList());
    await prefs.setString('patient_queue_history_$clinicId', encodedHistory);
  }

  Future<void> addToQueue(String name, String service, {String? windowId}) async {
    final int nextSeq = _queue.isEmpty ? 1 : _queue.map((e) => e.sequenceNumber).reduce((a, b) => a > b ? a : b) + 1;
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';

    final newItem = QueueItem(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      patientName: name,
      serviceType: service,
      timestamp: DateTime.now(),
      sequenceNumber: nextSeq,
      clinicId: clinicId,
      windowId: windowId,
    );

    // Generate audio immediately when adding to queue (not in a browser: no files or native
    // TTS there — the browser speaks calls live instead).
    if (!kIsWeb) try {
      debugPrint("Generating audio for new queue item: $name (#$nextSeq)");
      
      // Construct announce text
      String announceText = "تذكرة رقم $nextSeq ";
      if (_announcePrefix.isNotEmpty) announceText += "$_announcePrefix ";
      if (_speakPatientName) announceText += name;
      if (_announceSuffix.isNotEmpty) announceText += " $_announceSuffix";
      
      // Synthesize audio
      final base64Audio = await _synthesizeAudio(announceText);
      
      if (base64Audio != null) {
        newItem.base64Audio = base64Audio;
        // Save to database and file storage
        await _dbService.saveAudio(newItem, saveToFile: true);
        debugPrint("Audio generated and saved for queue item: $name");
      } else {
        debugPrint("Failed to generate audio for queue item: $name");
      }
    } catch (e) {
      debugPrint("Error generating audio for queue item: $e");
    }

    _queue.add(newItem);
    await _saveHistory();
    try {
      await _api.createQueueEntry(clinicId: clinicId, queueItemJson: newItem.toJson());
    } catch (e) {
      debugPrint('QueueProvider: create failed for ${newItem.id}: $e');
    }
    syncQueueRemote(); // Sync after adding (includes audio if generated)
    notifyListeners();
  }

  Future<void> markAsCalled(String id) async {
    final index = _queue.indexWhere((item) => item.id == id);
    if (index != -1) {
      _queue[index].isCalled = true;
      await _saveHistory();
      final clinicId = _currentUser?.clinicId ?? 'main_clinic';
      try {
        await _api.markQueueEntryCalled(clinicId: clinicId, queueEntryId: id);
      } catch (e) {
        debugPrint('QueueProvider: mark-called failed for $id: $e');
      }
      syncQueueRemote(); // Sync after calling
      notifyListeners();
    }
  }

  Future<void> removeFromQueue(String id, {bool moveToHistory = false}) async {
    if (moveToHistory) {
      final item = _queue.firstWhere((e) => e.id == id);
      _history.insert(0, item); // Newest first
    }
    _queue.removeWhere((item) => item.id == id);
    await _saveHistory();
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      await _api.deleteQueueEntry(clinicId: clinicId, queueEntryId: id);
    } catch (e) {
      debugPrint('QueueProvider: delete failed for $id: $e');
    }
    syncQueueRemote(); // Sync after removing
    notifyListeners();
  }

  Future<void> clearQueue() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    for (var item in _queue) {
      try {
        await _api.deleteQueueEntry(clinicId: clinicId, queueEntryId: item.id);
      } catch (e) {
        debugPrint('QueueProvider: delete failed for ${item.id}: $e');
      }
    }
    _queue.clear();
    await _saveHistory();
    syncQueueRemote(); // Sync after clear
    notifyListeners();
  }

  // --- Queue Windows (multi-window/per-doctor queue + TV display) ---

  Future<void> createWindow(String name) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final nextSortOrder = _windows.isEmpty ? 0 : _windows.map((w) => w.sortOrder).reduce((a, b) => a > b ? a : b) + 1;
    try {
      final response = await _api.createQueueWindow(clinicId: clinicId, name: name, sortOrder: nextSortOrder);
      _windows.add(QueueWindow.fromJson(ClinicSystemApiService.queueWindowResponseToJson(response)));
      _windows.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    } catch (e) {
      debugPrint('QueueProvider: create window failed for $name: $e');
    }
    syncQueueRemote();
    notifyListeners();
  }

  Future<void> renameWindow(String windowId, String newName) async {
    final index = _windows.indexWhere((w) => w.id == windowId);
    if (index == -1) return;
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      final response = await _api.updateQueueWindow(
        clinicId: clinicId,
        windowId: windowId,
        name: newName,
        sortOrder: _windows[index].sortOrder,
      );
      _windows[index] = QueueWindow.fromJson(ClinicSystemApiService.queueWindowResponseToJson(response));
    } catch (e) {
      debugPrint('QueueProvider: rename window failed for $windowId: $e');
    }
    syncQueueRemote();
    notifyListeners();
  }

  Future<void> reorderWindow(String windowId, int newSortOrder) async {
    final index = _windows.indexWhere((w) => w.id == windowId);
    if (index == -1) return;
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      final response = await _api.updateQueueWindow(
        clinicId: clinicId,
        windowId: windowId,
        name: _windows[index].name,
        sortOrder: newSortOrder,
      );
      _windows[index] = QueueWindow.fromJson(ClinicSystemApiService.queueWindowResponseToJson(response));
      _windows.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    } catch (e) {
      debugPrint('QueueProvider: reorder window failed for $windowId: $e');
    }
    syncQueueRemote();
    notifyListeners();
  }

  Future<void> setWindowStatus(String windowId, QueueWindowStatus status, {String? statusNote}) async {
    final index = _windows.indexWhere((w) => w.id == windowId);
    if (index == -1) return;
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    try {
      final response = await _api.updateQueueWindowStatus(
        clinicId: clinicId,
        windowId: windowId,
        status: queueWindowStatusToWire(status),
        statusNote: statusNote,
      );
      _windows[index] = QueueWindow.fromJson(ClinicSystemApiService.queueWindowResponseToJson(response));
    } catch (e) {
      debugPrint('QueueProvider: set window status failed for $windowId: $e');
    }
    syncQueueRemote();
    notifyListeners();
  }

  Future<void> deleteWindow(String windowId) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    _windows.removeWhere((w) => w.id == windowId);
    for (final item in _queue) {
      if (item.windowId == windowId) item.windowId = null;
    }
    if (_tvDisplayWindowId == windowId) await setTvDisplayWindowId(null);
    try {
      await _api.deleteQueueWindow(clinicId: clinicId, windowId: windowId);
    } catch (e) {
      debugPrint('QueueProvider: delete window failed for $windowId: $e');
    }
    await _saveHistory();
    syncQueueRemote();
    notifyListeners();
  }

  /// The "Call Next" action clinic staff take at a window: finds the next uncalled entry assigned
  /// to [windowId] (falling back to the unassigned pool if the window has none), marks it called
  /// through the existing single-entry flow, then records it as the window's current entry.
  /// Returns the called item so the caller can feed it into the same TTS flow the per-item call
  /// button already uses, or null if there was nothing left to call.
  Future<QueueItem?> callNextAtWindow(String windowId) async {
    final assigned = _queue.where((q) => !q.isCalled && q.windowId == windowId).toList()
      ..sort((a, b) => a.sequenceNumber.compareTo(b.sequenceNumber));
    final unassigned = _queue.where((q) => !q.isCalled && q.windowId == null).toList()
      ..sort((a, b) => a.sequenceNumber.compareTo(b.sequenceNumber));
    final next = assigned.isNotEmpty ? assigned.first : (unassigned.isNotEmpty ? unassigned.first : null);
    if (next == null) return null;

    await markAsCalled(next.id);
    // The server assigns the called entry to this window too (it may have come from the
    // unassigned pool) — mirror that locally so the ticket list's window filter/badge is
    // correct immediately, not just after the next realtime refetch.
    next.windowId = windowId;

    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final index = _windows.indexWhere((w) => w.id == windowId);
    try {
      final response = await _api.callAtQueueWindow(clinicId: clinicId, windowId: windowId, entryId: next.id);
      if (index != -1) _windows[index] = QueueWindow.fromJson(ClinicSystemApiService.queueWindowResponseToJson(response));
    } catch (e) {
      debugPrint('QueueProvider: call-at-window failed for $windowId: $e');
      if (index != -1) {
        _windows[index].currentEntryId = next.id;
        _windows[index].status = QueueWindowStatus.serving;
      }
    }
    syncQueueRemote();
    notifyListeners();
    return next;
  }

  // --- Remote Control Methods ---

  bool get isReceiverMode => _isReceiverMode;
  String get remoteReceiverIp => _remoteReceiverIp;
  bool get speakLocally => _speakLocally;
  String get deviceName => _deviceName;
  double get remoteVolume => _remoteVolume;
  int get backgroundColor => _backgroundColor;
  bool get isWaitingMode => _isWaitingMode;
  QueueItem? get currentAnnouncing => _currentAnnouncing;
  List<RemoteDevice> get discoveredReceivers => 
      _discoveredDevices.values.where((d) => d.isReceiver).toList();
      
  bool get isServerRunning => _remoteService.isServerRunning;
  bool get isConnectedToReceiver => _remoteService.isConnectedToReceiver;

  Future<void> setReceiverMode(bool enabled) async {
    _isReceiverMode = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('queue_is_receiver', enabled);
    if (kIsWeb) {
      // Browser: calls arrive from the server (no LAN sockets) — nothing else to start.
      if (!enabled) {
        _isWaitingMode = false;
        _currentAnnouncing = null;
      }
      notifyListeners();
      return;
    }
    
    if (enabled) {
      await _remoteService.disconnect();
      await _remoteService.startServer();
    } else {
      await _remoteService.stopServer();
      if (_remoteReceiverIp.isNotEmpty) {
        await _remoteService.connectToReceiver(_remoteReceiverIp);
      }
    }
    
    // Update discovery info
    await _remoteService.startDiscovery(_deviceName, _isReceiverMode);
    notifyListeners();
  }
  Future<void> setRemoteReceiverIp(String ip) async {
    _remoteReceiverIp = ip;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('queue_receiver_ip', ip);
    
    if (!_isReceiverMode && ip.isNotEmpty) {
      await _remoteService.connectToReceiver(ip);
    }
    notifyListeners();
  }

  Future<void> setDeviceName(String name) async {
    _deviceName = name;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('queue_device_name', name);
    if (kIsWeb) {
      notifyListeners();
      return;
    }
    
    // Restart discovery with new name
    await _remoteService.startDiscovery(_deviceName, _isReceiverMode);
    notifyListeners();
  }

  Future<void> setRemoteVolume(double level) async {
    _remoteVolume = level;
    _remoteService.sendCommand(RemoteCommand(
      type: RemoteCommandType.volume,
      data: {'level': level},
    ));
    notifyListeners();
  }

  Future<void> setSpeakLocally(bool enabled) async {
    _speakLocally = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('queue_speak_locally', enabled);
    notifyListeners();
  }

  Future<void> setBackgroundColor(int color) async {
    _backgroundColor = color;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('queue_bg_color', color);
    
    _remoteService.sendCommand(RemoteCommand(
      type: RemoteCommandType.color,
      data: {'color': color},
    ));
    notifyListeners();
  }

  Future<void> setReceiverWaiting(bool enabled) async {
    _isWaitingMode = enabled;
    if (!enabled) _currentAnnouncing = null;
    _remoteService.sendCommand(RemoteCommand(
      type: RemoteCommandType.standby,
      data: {'waiting': enabled},
    ));
    notifyListeners();
  }

  Future<String?> getLocalIp() async {
    if (kIsWeb) return null;
    return await _remoteService.getLocalIp();
  }

  void triggerRemoteAnnounce(String name, int number) {
    // Also track what is currently being announced for fullscreen UI
    final item = _queue.firstWhere((e) => e.patientName == name && e.sequenceNumber == number, orElse: () => _queue.isNotEmpty ? _queue.first : QueueItem(id: 'err', patientName: name, serviceType: '', timestamp: DateTime.now(), sequenceNumber: number));
    _currentAnnouncing = item;
    _isWaitingMode = true;
    
    _remoteService.sendCommand(RemoteCommand(
      type: RemoteCommandType.announce,
      data: {
        'name': name, 
        'number': number,
        'repeatCount': _repeatCount,
      },
    ));
    notifyListeners();
  }

  Future<String?> _synthesizeAudio(String text) async {
    if (kIsWeb) return null;
    try {
      debugPrint("Synthesizing audio START for: $text");
      
      // Get temporary directory
      final tempDir = await getTemporaryDirectory();
      final fileName = 'tts_${DateTime.now().millisecondsSinceEpoch}.wav';
      final fullPath = '${tempDir.path}/$fileName';
      
      debugPrint("Target file path: $fullPath");
      
      // Try native TTS first (Android only)
      if (Platform.isAndroid) {
        debugPrint("Using native Android TTS...");
        final success = await NativeTtsService.synthesizeToFile(text, fullPath);
        
        if (success) {
          // Wait a bit for file to be fully written
          await Future.delayed(const Duration(milliseconds: 500));
          
          final file = File(fullPath);
          if (await file.exists()) {
            final size = await file.length();
            debugPrint("Native TTS SUCCESS! File size: $size bytes");
            
            if (size > 0) {
              final bytes = await file.readAsBytes();
              final base64Audio = base64Encode(bytes);
              try { await file.delete(); } catch (_) {}
              return base64Audio;
            } else {
              debugPrint("File exists but is empty");
              try { await file.delete(); } catch (_) {}
            }
          } else {
            debugPrint("Native TTS reported success but file not found");
          }
        } else {
          debugPrint("Native TTS synthesis failed, falling back to flutter_tts");
        }
      }
      
      // Fallback to flutter_tts (for non-Android or if native fails)
      debugPrint("Using flutter_tts fallback...");
      final FlutterTts flutterTts = FlutterTts();
      await flutterTts.setLanguage("ar");
      
      final completer = Completer<void>();
      bool completionCalled = false;
      
      flutterTts.setCompletionHandler(() {
        debugPrint("FlutterTTS Completion Handler called");
        completionCalled = true;
        if (!completer.isCompleted) completer.complete();
      });
      
      flutterTts.setErrorHandler((msg) {
        debugPrint("FlutterTTS Error Handler: $msg");
        if (!completer.isCompleted) completer.completeError(msg);
      });

      debugPrint("Attempting flutter_tts synthesis to: $fullPath");
      await flutterTts.synthesizeToFile(text, fullPath);

      try {
        await completer.future.timeout(const Duration(seconds: 5));
      } catch (e) {
        debugPrint("FlutterTTS timeout");
      }
      
      await Future.delayed(const Duration(milliseconds: 1500));

      // Check if file exists
      File f = File(fullPath);
      if (await f.exists()) {
        final size = await f.length();
        debugPrint("FlutterTTS file found with size: $size bytes");
        
        if (size > 0) {
          final bytes = await f.readAsBytes();
          final base64Audio = base64Encode(bytes);
          try { await f.delete(); } catch (_) {}
          return base64Audio;
        } else {
          debugPrint("FlutterTTS file exists but is empty");
          try { await f.delete(); } catch (_) {}
        }
      } else {
        debugPrint("FlutterTTS file not found at: $fullPath");
        
        // Last resort: scan directory for any recent WAV files
        try {
          debugPrint("Scanning ${tempDir.path} for recent audio files...");
          final files = tempDir.listSync();
          for (var file in files) {
            if (file is File && file.path.endsWith('.wav')) {
              final stat = await file.stat();
              final age = DateTime.now().difference(stat.modified);
              
              if (age.inSeconds < 10 && stat.size > 0) {
                debugPrint("Found recent WAV: ${file.path} (${stat.size} bytes, ${age.inSeconds}s old)");
                final bytes = await file.readAsBytes();
                final base64Audio = base64Encode(bytes);
                try { await file.delete(); } catch (_) {}
                return base64Audio;
              }
            }
          }
        } catch (e) {
          debugPrint("Error scanning directory: $e");
        }
      }
      
      debugPrint("Failed to synthesize audio after all attempts.");
      debugPrint("Completion handler was called: $completionCalled");
      
    } catch (e) {
      debugPrint("Synthesis error: $e");
    }
    return null;
  }

  Future<void> triggerRemoteAudioAnnounce(String id, String name, int number, String text) async {
    final base64Audio = await _synthesizeAudio(text);

    if (base64Audio != null) {
        // Cache locally on sender (update existing or create temp for DB)
        final index = _queue.indexWhere((q) => q.id == id);
        if (index != -1) {
          _queue[index].base64Audio = base64Audio;
          _dbService.saveAudio(_queue[index]);
        } else {
          // Save ad-hoc item for testing or historical compatibility
           _dbService.saveAudio(QueueItem(
             id: id,
             patientName: name, 
             serviceType: '', 
             timestamp: DateTime.now(), 
             sequenceNumber: number,
             base64Audio: base64Audio
           ));
        }

        _remoteService.sendCommand(RemoteCommand(
          type: RemoteCommandType.audioAnnounce,
          data: {
            'id': id,
            'name': name,
            'number': number,
            'audio': base64Audio,
            'repeatCount': _repeatCount,
          },
        ));
    } else {
        triggerRemoteAnnounce(name, number);
    }
  }

  void syncQueueRemote() {
    _remoteService.sendCommand(RemoteCommand(
      type: RemoteCommandType.syncQueue,
      data: {
        'queue': _queue.map((item) => item.toJson()).toList(),
        'windows': _windows.map((w) => w.toJson()).toList(),
      },
    ));
  }

  @override
  void dispose() {
    _remoteCommandSub?.cancel();
    _cloudSub?.cancel();
    _reconnectTimer?.cancel();
    _remoteService.dispose();
    super.dispose();
  }
}

class RemoteDevice {
  final String name;
  final String ip;
  final bool isReceiver;
  final DateTime lastSeen;

  RemoteDevice({
    required this.name,
    required this.ip,
    required this.isReceiver,
    required this.lastSeen,
  });
}
