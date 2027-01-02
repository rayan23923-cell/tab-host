import 'platform/web_default_font.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'screens/printing_settings_screen.dart';
import 'screens/super_admin_management_screen.dart';
import 'screens/debug_permissions_screen.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'firebase_options.dart';
import 'config/api_config.dart';
import 'package:provider/provider.dart';
import 'screens/login_screen.dart';
import 'screens/dashboard_screen.dart';
import 'theme/app_theme.dart';
import 'providers/printer_provider.dart';
import 'providers/ticket_provider.dart';
import 'screens/printer_screen.dart';
import 'screens/ticket_designer_screen.dart';
import 'widgets/auth_wrapper.dart';
import 'screens/template_list_screen.dart';
import 'screens/drug_catalog_screen.dart';
import 'screens/prescription_screen.dart';
import 'screens/prescription_history_screen.dart';
import 'screens/queue_screen.dart';
import 'providers/drug_catalog_provider.dart';
import 'providers/prescription_provider.dart';
import 'providers/ready_prescription_provider.dart';
import 'providers/prescription_history_provider.dart';
import 'providers/patient_provider.dart';
import 'screens/add_patient_screen.dart';
import 'screens/patient_details_screen.dart';
import 'screens/patient_list_screen.dart';
import 'providers/queue_provider.dart';
import 'providers/cost_provider.dart';
import 'providers/l10n_provider.dart';
import 'providers/medical_condition_provider.dart';
import 'providers/oral_condition_provider.dart';
import 'screens/costs_screen.dart';
import 'screens/dental_accounts_screen.dart';
import 'screens/queue_history_screen.dart';
import 'screens/appointments_screen.dart';
import 'screens/system_users_screen.dart';
import 'screens/medical_conditions_screen.dart';
import 'screens/oral_conditions_screen.dart';
import 'screens/stock_screen.dart';
import 'screens/services_management_screen.dart';
import 'providers/backup_provider.dart';
import 'providers/stock_provider.dart';
import 'providers/service_provider.dart';
import 'providers/todo_provider.dart';
import 'providers/note_provider.dart';
import 'screens/todo_list_screen.dart';
import 'screens/inventory_todo_screen.dart';
import 'screens/notes_screen.dart';
import 'screens/messages_screen.dart';
import 'screens/ai_assistant_screen.dart';
import 'providers/message_provider.dart';
import 'screens/settings_screen.dart';
import 'providers/permission_provider.dart';
import 'providers/theme_provider.dart';
import 'utils/pdf_utils.dart';
import 'providers/clinic_provider.dart';
import 'providers/expense_provider.dart';
import 'screens/expenses_screen.dart';
import 'screens/logs_screen.dart';
import 'screens/archived_patients_screen.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'services/clinic_system_api_service.dart';
import 'services/notification_service.dart';
import 'providers/log_provider.dart';
import 'screens/profile_screen.dart';
import 'screens/doctor_dashboard_screen.dart';
import 'screens/pharmacy_screen.dart';
import 'screens/departmental_finance_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/main_shell.dart';
import 'providers/pharmacy_provider.dart';
import 'providers/update_provider.dart';
import 'providers/menu_prefs_provider.dart';
import 'services/connection_monitor.dart';
import 'widgets/connection_banner.dart';
import 'widgets/license_banner.dart';
import 'services/server_license.dart';
import 'widgets/in_app_notice_host.dart';
import 'providers/update_admin_provider.dart';
import 'screens/laboratory_screen.dart';
import 'screens/update_upload_screen.dart';
import 'providers/laboratory_provider.dart';
import 'providers/xray_provider.dart';
import 'providers/notification_control_provider.dart';
import 'screens/tv_setup_screen.dart';
import 'providers/cosmetic_provider.dart';
import 'screens/cosmetic_screen.dart';
import 'screens/medical_assessment_screen.dart';
import 'providers/clinic_management_provider.dart';
import 'screens/super_admin_dashboard.dart';
import 'screens/accountant_screen.dart';
import 'widgets/clinic_sidebar.dart';



import 'screens/xray_screen.dart';
import 'services/vpn_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:flutter/foundation.dart';
import 'dart:io';
import 'package:window_manager/window_manager.dart';
import 'package:tray_manager/tray_manager.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void main() {
  runZonedGuarded(() async {
    debugPrint('AZO: main() started');
    WidgetsFlutterBinding.ensureInitialized();
    debugPrint('AZO: WidgetsFlutterBinding initialized');
    await registerWebDefaultFont();
    if (!kIsWeb && Platform.isWindows) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      debugPrint('AZO: SQLite FFI initialized (Windows)');
      
      await windowManager.ensureInitialized();
      WindowOptions windowOptions = const WindowOptions(
        size: Size(1280, 720),
        center: true,
        backgroundColor: Colors.transparent,
        skipTaskbar: false,
        titleBarStyle: TitleBarStyle.normal,
      );
      windowManager.waitUntilReadyToShow(windowOptions, () async {
        await windowManager.show();
        await windowManager.focus();
        await windowManager.setPreventClose(true);
      });
    }
    debugPrint('AZO: App starting (Safe Mode)...');
// ... existing initialization code ...

    try {
      debugPrint('AZO: Loading clinic-system API config...');
      await ApiConfig.load();
      // Watches the clinic server, reconnects on its own and follows it to a new address.
      ConnectionMonitor.instance.start();
      // The clinic server's licence (trial, activated, stopped), for the strip and the licence screen.
      ServerLicense.instance.start();
      debugPrint('AZO: clinic-system API base URL: ${ApiConfig.baseUrl}');
    } catch (e) {
      debugPrint('clinic-system API config load suppressed: $e');
    }

    // Ensure all errors are caught and logged
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      debugPrint('Flutter Error: ${details.exception}');
    };

    try {
      debugPrint('AZO: Initializing Firebase...');
      // A device on clinic-host's local-only hotspot (or any Wi-Fi with no real internet route)
      // has no path to Firebase's servers at all. Without this timeout, Firebase's own SDK can
      // sit retrying for a long time before it ever throws — and since this whole block runs
      // before runApp() below, that hang was the app's "white screen, no response" on that
      // network: nothing had failed, the very first frame just hadn't been reached yet.
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      ).timeout(const Duration(seconds: 8));

      // Enable offline persistence for Windows
      if (!kIsWeb && Platform.isWindows) {
        FirebaseFirestore.instance.settings = const Settings(
          persistenceEnabled: true,
          cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
        );
        debugPrint('AZO: Firestore offline persistence enabled (Windows)');
      }

      debugPrint('AZO: Firebase initialized');
    } catch (e) {
      debugPrint('Firebase init suppressed: $e');
    }

    try {
      debugPrint('AZO: Initializing Notifications...');
      // Same reasoning as the Firebase timeout above — FCM topic subscription inside this call
      // reaches out to Firebase's servers too, and must not be allowed to block first paint
      // indefinitely on a no-internet network.
      await NotificationService.initialize().timeout(const Duration(seconds: 8));
      debugPrint('AZO: Notifications initialized');
    } catch (e) {
      debugPrint('Notifications init suppressed: $e');
    }
    
    debugPrint('AZO: Initializing PDF Fonts...');
    await PdfUtils.init();
    debugPrint('AZO: PDF Fonts initialized');
    
    // Providers check isLoggedIn when the saved user is restored; without the tokens loaded
    // first they skipped the server, which left the web version's lists empty.
    try {
      await ClinicSystemApiService().loadSavedTokens();
    } catch (e) {
      debugPrint('AZO: loading saved session failed: $e');
    }

    debugPrint('AZO: Calling runApp...');
    runApp(
      MultiProvider(
        providers: [
          // Providers... same as before
          ChangeNotifierProvider(create: (_) => PermissionProvider()),
          ChangeNotifierProxyProvider<PermissionProvider, ClinicProvider>(
            create: (_) => ClinicProvider(),
            update: (_, permissionProvider, clinicProvider) => clinicProvider!..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProxyProvider<PermissionProvider, L10nProvider>(
            create: (_) => L10nProvider(),
            update: (_, permissionProvider, l10nProvider) => l10nProvider!..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => PrinterProvider()),
          ChangeNotifierProxyProvider<PermissionProvider, TicketProvider>(
            create: (_) => TicketProvider(),
            update: (_, permissionProvider, ticketProvider) => ticketProvider!..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProxyProvider<PermissionProvider, LogProvider>(
            create: (_) => LogProvider(),
            update: (_, permissionProvider, logProvider) => logProvider!..updateCurrentUser(permissionProvider.currentUser),
          ),
           ChangeNotifierProvider(create: (_) {
             final vpn = VpnService();
             vpn.initialize('wg-client').catchError((e) => debugPrint('VPN error: $e'));
             return vpn;
          }),
          ChangeNotifierProxyProvider2<LogProvider, PermissionProvider, DrugCatalogProvider>(
            create: (_) => DrugCatalogProvider(),
            update: (_, logProvider, permissionProvider, drugProvider) => drugProvider!
              ..setLogProvider(logProvider)
              ..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProvider(create: (_) => PrescriptionProvider()),
          ChangeNotifierProvider(create: (_) => ReadyPrescriptionProvider()),
          ChangeNotifierProxyProvider2<LogProvider, PermissionProvider, PrescriptionHistoryProvider>(
            create: (_) => PrescriptionHistoryProvider(),
            update: (_, logProvider, permissionProvider, historyProvider) => historyProvider!
              ..setLogProvider(logProvider)
              ..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProxyProvider2<PermissionProvider, ClinicProvider, QueueProvider>(
            create: (_) => QueueProvider(),
            update: (_, permissionProvider, clinicProvider, queueProvider) => queueProvider!
              ..updateCurrentUser(permissionProvider.currentUser)
              ..updateSettingsFromClinic(
                repeatCount: clinicProvider.queueRepeatCount,
                voiceGender: clinicProvider.queueVoiceGender,
                ringtone: clinicProvider.queueRingtone,
                speakPatientName: clinicProvider.speakPatientName,
                announcePrefix: '', // Can be added to clinicProvider if needed
                announceSuffix: '',
              ),
          ),
          ChangeNotifierProxyProvider<PermissionProvider, PatientProvider>(
            create: (_) => PatientProvider(),
            update: (_, permissionProvider, patientProvider) => patientProvider!..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProxyProvider<PermissionProvider, MessageProvider>(
            create: (_) => MessageProvider(),
            update: (_, permissionProvider, messageProvider) => messageProvider!..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProxyProvider2<LogProvider, PermissionProvider, CostProvider>(
            create: (_) => CostProvider(),
            update: (_, logProvider, permissionProvider, costProvider) => costProvider!
              ..setLogProvider(logProvider)
              ..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProvider(create: (_) => BackupProvider()),
          ChangeNotifierProxyProvider<PermissionProvider, MedicalConditionProvider>(
            create: (_) => MedicalConditionProvider(),
            update: (_, permissionProvider, medicalProvider) => medicalProvider!..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProxyProvider<PermissionProvider, OralConditionProvider>(
            create: (_) => OralConditionProvider(),
            update: (_, permissionProvider, oralProvider) => oralProvider!..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProxyProvider<PermissionProvider, StockProvider>(
            create: (_) => StockProvider(),
            update: (_, permissionProvider, stockProvider) => stockProvider!..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProxyProvider<PermissionProvider, ServiceProvider>(
            create: (_) => ServiceProvider(),
            update: (_, permissionProvider, serviceProvider) => serviceProvider!..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProxyProvider<PermissionProvider, ToDoProvider>(
            create: (_) => ToDoProvider(),
            update: (_, permissionProvider, todoProvider) => todoProvider!..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProxyProvider<PermissionProvider, NoteProvider>(
            create: (_) => NoteProvider(),
            update: (_, permissionProvider, noteProvider) => noteProvider!..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProxyProvider2<LogProvider, PermissionProvider, ExpenseProvider>(
            create: (_) => ExpenseProvider(),
            update: (_, logProvider, permissionProvider, expenseProvider) => expenseProvider!
              ..setLogProvider(logProvider)
              ..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProxyProvider2<PermissionProvider, ClinicProvider, PharmacyProvider>(
            create: (_) => PharmacyProvider(),
            update: (_, permissionProvider, clinicProvider, pharmacyProvider) => pharmacyProvider!
              ..updateCurrentUser(permissionProvider.currentUser)
              ..updateSettingsFromClinic(reportPaperType: clinicProvider.pharmacyReportPaperType),
          ),
          ChangeNotifierProxyProvider<PermissionProvider, LaboratoryProvider>(
            create: (_) => LaboratoryProvider(),
            update: (_, permissionProvider, laboratoryProvider) => laboratoryProvider!..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProxyProvider<PermissionProvider, XRayProvider>(
            create: (_) => XRayProvider(),
            update: (_, permissionProvider, xrayProvider) => xrayProvider!..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProxyProvider<PermissionProvider, NotificationControlProvider>(
            // Not lazy: it listens for the server's notifications, which must work on every
            // screen, not only after the notification settings were opened once.
            lazy: false,
            create: (_) => NotificationControlProvider(),
            update: (_, permissions, notifier) => notifier!..initListeners(permissions),
          ),
          ChangeNotifierProxyProvider<PermissionProvider, CosmeticProvider>(
            create: (_) => CosmeticProvider(),
            update: (_, permissionProvider, cosmeticProvider) => cosmeticProvider!..updateCurrentUser(permissionProvider.currentUser),
          ),
          ChangeNotifierProvider(create: (_) => ClinicManagementProvider()),
          ChangeNotifierProxyProvider<PermissionProvider, MenuPrefsProvider>(
            create: (_) => MenuPrefsProvider(),
            update: (_, permissions, menu) => menu!..loadFor(permissions.currentUser),
          ),
          ChangeNotifierProvider(create: (_) => UpdateProvider()),
          ChangeNotifierProvider(create: (_) => UpdateAdminProvider()),
        ],
        child: const AZOApp(),
      ),
    );
  }, (error, stack) {
    debugPrint('GLOBAL STARTUP CRASH: $error');
    debugPrint(stack.toString());
  });
}

class AZOApp extends StatefulWidget {
  const AZOApp({super.key});

  @override
  State<AZOApp> createState() => _AZOAppState();
}

class _AZOAppState extends State<AZOApp> with WindowListener, TrayListener {
  StreamSubscription? _notificationSub;
  StreamSubscription? _toastClickSub;

  @override
  void initState() {
    super.initState();
    debugPrint('AZO: AZOApp initState');
    _setupNotificationListener();
    windowManager.addListener(this);
    trayManager.addListener(this);
    _initSystemTray();
  }

  Future<void> _initSystemTray() async {
    if (!kIsWeb && Platform.isWindows) {
      try {
        await trayManager.setIcon(
          'assets/images/app_icon_new.png', // Use PNG which is known to exist, tray_manager supports it
        );
      } catch (e) {
        debugPrint('AZO: System Tray Icon Error: $e');
        // Try fallback to ico if png fails, or just ignore
         try {
            await trayManager.setIcon('assets/images/app_icon_new.ico');
         } catch (e2) {
             debugPrint('AZO: System Tray Icon Fallback Error: $e2');
         }
      }
      
      Menu menu = Menu(
        items: [
          MenuItem(
            key: 'show_window',
            label: 'Show',
          ),
           MenuItem(
            key: 'hide_window',
            label: 'Hide',
          ),
          MenuItem.separator(),
          MenuItem(
            key: 'exit_app',
            label: 'Exit',
          ),
        ],
      );
      
      try {
        await trayManager.setContextMenu(menu);
      } catch (e) {
        debugPrint('AZO: System Tray Menu Error: $e');
      }
    }
  }

  @override
  void onTrayIconMouseDown() {
    windowManager.show();
  }

  @override
  void onTrayIconRightMouseDown() {
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    if (menuItem.key == 'show_window') {
      windowManager.show();
    } else if (menuItem.key == 'hide_window') {
      windowManager.hide();
    } else if (menuItem.key == 'exit_app') {
      windowManager.destroy(); // Properly close
    }
  }

  @override
  void onWindowClose() async {
    bool _isPreventClose = await windowManager.isPreventClose();
    if (_isPreventClose) {
      await windowManager.hide();
    } else {
       await windowManager.hide();
    }
  }

  @override 
  void dispose() {
    windowManager.removeListener(this);
    trayManager.removeListener(this);
    _notificationSub?.cancel();
    _toastClickSub?.cancel();
    super.dispose();
  }

  void _setupNotificationListener() {
    // Windows: the window may be hidden in the tray when a toast is clicked.
    _toastClickSub = NotificationService.onToastClick.listen((_) async {
      await windowManager.show();
      await windowManager.focus();
    });
    _notificationSub = NotificationService.onNotificationTap.listen((payload) {
      if (payload == null) return;
      
      debugPrint('AZOApp: Notification tapped with payload: $payload');
      
      // Use the navigatorKey to push routes
      final nav = navigatorKey.currentState;
      if (nav == null) return;

      switch (payload) {
        case 'lab_request':
          // Navigate to Laboratory Screen (or specialized tab if needed)
          nav.pushNamed('/laboratory');
          break;
        case 'xray_request':
          nav.pushNamed('/xray'); // We added this route
          break;
        case 'pharmacy_request':
          nav.pushNamed('/pharmacy');
          break;
        case 'cosmetic_request':
          nav.pushNamed('/cosmetic');
          break;
        case 'patient_assigned':
          nav.pushNamed('/patient_list');
          break;
        case 'message':
          nav.pushNamed('/messages');
          break;
        // Add more cases as needed
        default:
          if (payload.startsWith('assign_')) {
             nav.pushNamed('/appointment');
          }
          break;
      }
    });
  }



  @override
  Widget build(BuildContext context) {
    debugPrint('AZO: AZOApp build');
    final l10n = Provider.of<L10nProvider>(context);
    final themeProvider = Provider.of<ThemeProvider>(context);

    return MaterialApp(
      navigatorKey: navigatorKey, // Crucial for global navigation
      // Every screen gets the "no server connection" strip on top.
      builder: (context, child) => ConnectionBannerHost(
        // The server licence's strip (trial ending, view only, stopped) under the connection strip.
        child: LicenseBannerHost(
          navigatorKey: navigatorKey,
          child: InAppNoticeHost(child: child ?? const SizedBox.shrink()),
        ),
      ),
      title: l10n.clinicName,
      debugShowCheckedModeBanner: false,
      theme: themeProvider.lightTheme,
      darkTheme: themeProvider.darkTheme,
      themeMode: themeProvider.mode,
      themeAnimationDuration: const Duration(milliseconds: 250),
      locale: l10n.locale,
      supportedLocales: const [
        Locale('en'),
        Locale('ar'),
      ],
      localizationsDelegates: [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      initialRoute: '/',
      routes: {
        '/': (context) => const AuthWrapper(),
        '/login': (context) => const LoginScreen(),
        '/dashboard': (context) => const MainShell(),
        '/main': (context) => const MainShell(),
        '/printer': (context) => const PrinterScreen(),
        '/ticket_designer': (context) => const TicketDesignerScreen(),
        '/templates': (context) => const TemplateListScreen(),
        '/catalog': (context) => const DrugCatalogScreen(),
        '/prescription': (context) => const PrescriptionScreen(),
        '/history': (context) => const PrescriptionHistoryScreen(),
        '/queue': (context) => const QueueScreen(),
        '/patient_list': (context) => const PatientListScreen(),
        '/add_patient': (context) => const AddPatientScreen(),
        '/patient_details': (context) {
          final args = ModalRoute.of(context)!.settings.arguments as String;
          return PatientDetailsScreen(patientId: args);
        },
        '/costs': (context) => const CostsScreen(),
        '/dental_accounts': (context) => const DentalAccountsScreen(),
        '/appointments': (context) => const AppointmentsScreen(),
        '/system_users': (context) => const SystemUsersScreen(),
        '/medical_conditions': (context) => const MedicalConditionsScreen(),
        '/oral_conditions': (context) => const OralConditionsScreen(),
        '/stock': (context) => const StockScreen(),
        '/services': (context) => const ServicesManagementScreen(),
        '/doctor_shares': (context) => const DoctorSharesScreen(),
        '/todo': (context) => const ToDoListScreen(),
        '/notes': (context) => const NotesScreen(),
        '/messages': (context) => const MessagesScreen(),
        '/ai_assistant': (context) => const AiAssistantScreen(),
        '/settings': (context) => const SettingsScreen(),
        '/expenses': (context) => const ExpensesScreen(),
        '/logs': (context) => const LogsScreen(),
        '/archived_patients': (context) => const ArchivedPatientsScreen(),
        '/profile': (context) => const ProfileScreen(),
        '/clinic_info': (context) => const ClinicSidebar(),
        '/doctor_dashboard': (context) => const DoctorDashboardScreen(),
        '/pharmacy': (context) => PharmacyScreen(initialTab: ModalRoute.of(context)?.settings.arguments as String?),
        '/tv_setup': (context) => const TvSetupScreen(),
        '/laboratory': (context) => const LaboratoryScreen(),
        '/departmental_finance': (context) => const DepartmentalFinanceScreen(),
        '/reports': (context) => const ReportsScreen(),
        '/cosmetic': (context) => const CosmeticScreen(),
        '/xray': (context) => const XRayScreen(),
        '/inventory_todo': (context) => const InventoryTodoScreen(),
        '/medical_assessment': (context) {
          final args = ModalRoute.of(context)!.settings.arguments as String;
          return MedicalAssessmentScreen(patientId: args);
        },
        '/accountant': (context) => const AccountantScreen(),
        '/printing_settings': (context) => const PrintingSettingsScreen(),
        '/super_admin_management': (context) => const SuperAdminManagementScreen(),
        '/update_upload': (context) => const UpdateUploadScreen(),
        '/debug': (context) => const DebugPermissionsScreen(),
      },

    );
  }
}
