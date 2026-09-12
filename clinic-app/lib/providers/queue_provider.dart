import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/queue_item.dart';
import '../services/remote_sync_service.dart';
import '../services/firebase_sync_service.dart';
import '../models/clinic_user.dart';
import '../models/remote_command.dart';
import 'dart:async';
import '../services/local_db_service.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/native_tts_service.dart';

class QueueProvider with ChangeNotifier {
  List<QueueItem> _queue = [];
  List<QueueItem> _history = [];
  bool _isLoading = true;
  bool _hasMore = true;
  DocumentSnapshot? _lastSnapshot;
  ClinicUser? _currentUser;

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
  
  // Firebase
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
  final LocalDbService _dbService = LocalDbService();
  
  // Callback for UI to trigger TTS
  void Function(String id, String name, int number, int repeatCount)? onRemoteAnnounce;
  void Function(double volume)? onVolumeChanged;

  List<QueueItem> get queue => _queue;
  List<QueueItem> get history => _history;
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
      // fetchInitialQueue involves network and Firestore calls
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

  void _initCloudListener() {
    _cloudSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || FirebaseAuth.instance.currentUser == null) {
      debugPrint('QueueProvider: Skipping cloud listener (No Auth/Clinic context)');
      return;
    }
    _cloudSub = _firebaseSync.getCollectionStream(
      'queue',
      clinicId: clinicId
    ).listen((data) {
      if (data.isNotEmpty) {
        bool changed = false;
        final Set<String> cloudIds = {};
        
        for (var item in data) {
           final cloudQueueItem = QueueItem.fromJson(item);
           cloudIds.add(cloudQueueItem.id);
           
           final index = _queue.indexWhere((q) => q.id == cloudQueueItem.id);
           if (index == -1) {
             _queue.add(cloudQueueItem);
             changed = true;
           } else {
             _queue[index] = cloudQueueItem;
             changed = true;
           }
        }
        
        final idsToRemove = _queue.where((q) => !cloudIds.contains(q.id)).map((q) => q.id).toList();
        if (idsToRemove.isNotEmpty) {
          _queue.removeWhere((q) => idsToRemove.contains(q.id));
          changed = true;
        }

        if (changed) {
          _queue.sort((a, b) => a.sequenceNumber.compareTo(b.sequenceNumber));
          _saveHistory();
          notifyListeners();
        }
      } else {
        if (_queue.isNotEmpty) {
           _queue.clear();
           _saveHistory();
           notifyListeners();
        }
      }
    }, onError: (e) => debugPrint('QueueProvider: Cloud stream error: $e'));
  }

  Future<void> fetchInitialQueue() async {
    if (_isLoading && _queue.isNotEmpty) return;
    _isLoading = true;
    _hasMore = true;
    _lastSnapshot = null;
    notifyListeners();

    await _fetchQueue();
  }

  Future<void> fetchMore() async {
    if (_isLoading || !_hasMore) return;
    _isLoading = true;
    notifyListeners();

    await _fetchQueue();
  }

  Future<void> _fetchQueue() async {
    try {
      final snapshot = await _firebaseSync.fetchCollectionPaginated(
        'queue',
        limit: 50,
        startAfter: _lastSnapshot,
        orderByField: 'sequenceNumber',
        descending: false,
        clinicId: _currentUser?.clinicId ?? 'main_clinic',
      );

      if (snapshot.docs.isNotEmpty) {
        final newItems = snapshot.docs.map((doc) => QueueItem.fromJson(doc.data())).toList();
        
        for (var item in newItems) {
          final index = _queue.indexWhere((q) => q.id == item.id);
          if (index == -1) {
            _queue.add(item);
          } else {
            _queue[index] = item;
          }
        }
        
        _lastSnapshot = snapshot.docs.last;
        
        if (snapshot.docs.length < 50) {
          _hasMore = false;
        }
      } else {
        _hasMore = false;
      }
      
      _queue.sort((a, b) => a.sequenceNumber.compareTo(b.sequenceNumber));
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
        
        onRemoteAnnounce?.call('remote', name, number, repeatCount);
      } else if (command.type == RemoteCommandType.volume) {
        final volume = (command.data['level'] as num).toDouble();
        onVolumeChanged?.call(volume);
      } else if (command.type == RemoteCommandType.syncQueue) {
        final List<dynamic> queueData = command.data['queue'];
        _queue = queueData.map((item) => QueueItem.fromJson(item)).toList();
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
      final cloudData = await _firebaseSync.fetchCollection(
        'queue',
        clinicId: clinicId
      );
      if (cloudData == null) {
        debugPrint('QueueProvider: Cloud fetch failed, skipping sync.');
        _isLoading = false;
        notifyListeners();
        return 'Sync Error: Connection/Permission Failure';
      }
      final Set<String> cloudIds = {};
      
      for (var item in cloudData) {
         final cloudQueueItem = QueueItem.fromJson(item);
         cloudIds.add(cloudQueueItem.id);
         
         final index = _queue.indexWhere((q) => q.id == cloudQueueItem.id);
         if (index == -1) {
           _queue.add(cloudQueueItem);
           pulled++;
         } else {
           _queue[index] = cloudQueueItem;
         }
      }
      
      _queue.sort((a, b) => a.sequenceNumber.compareTo(b.sequenceNumber));
      await _saveHistory();
      
      for (var q in _queue) {
        if (!cloudIds.contains(q.id)) {
          final queueItemToSync = q.clinicId.isEmpty ? q.copyWith(clinicId: clinicId) : q;
          await _firebaseSync.syncData('queue', q.id, queueItemToSync.toJson());
          pushed++;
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

    debugPrint('QueueProvider: Settings loaded. ReceiverMode: $_isReceiverMode');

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

  Future<void> _saveHistory() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final prefs = await SharedPreferences.getInstance();
    final String encoded = jsonEncode(_queue.map((item) => item.toJson()).toList());
    await prefs.setString('patient_queue_$clinicId', encoded);
    
    final String encodedHistory = jsonEncode(_history.map((item) => item.toJson()).toList());
    await prefs.setString('patient_queue_history_$clinicId', encodedHistory);
  }

  Future<void> addToQueue(String name, String service) async {
    final int nextSeq = _queue.isEmpty ? 1 : _queue.map((e) => e.sequenceNumber).reduce((a, b) => a > b ? a : b) + 1;
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    
    final newItem = QueueItem(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      patientName: name,
      serviceType: service,
      timestamp: DateTime.now(),
      sequenceNumber: nextSeq,
      clinicId: clinicId,
    );

    // Generate audio immediately when adding to queue
    try {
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
    _firebaseSync.syncData('queue', newItem.id, newItem.toJson());
    syncQueueRemote(); // Sync after adding (includes audio if generated)
    notifyListeners();
  }

  Future<void> markAsCalled(String id) async {
    final index = _queue.indexWhere((item) => item.id == id);
    if (index != -1) {
      _queue[index].isCalled = true;
      await _saveHistory();
      _firebaseSync.syncData('queue', id, _queue[index].toJson());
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
    _firebaseSync.deleteData('queue', id);
    syncQueueRemote(); // Sync after removing
    notifyListeners();
  }

  Future<void> clearQueue() async {
    for (var item in _queue) {
      _firebaseSync.deleteData('queue', item.id);
    }
    _queue.clear();
    await _saveHistory();
    syncQueueRemote(); // Sync after clear
    notifyListeners();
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
      data: {'queue': _queue.map((item) => item.toJson()).toList()},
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
