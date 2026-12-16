import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:excel/excel.dart' as xl;
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyEvent, MethodChannel, SystemUiOverlayStyle, rootBundle;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

typedef ExpenseRecord = Map<String, dynamic>;

final GlobalKey<ScaffoldMessengerState> rootScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

const Duration appInactivityTimeout = Duration(minutes: 5);
const String defaultOrgId = 'rpam_purna';

Map<String, dynamic> defaultRpamOrgData() => <String, dynamic>{
      'orgId': defaultOrgId,
      'name': 'Ramrao Patil Ayurved Mahavidyalaya & Rugnalaya',
      'shortName': 'RPAM MANAGER',
      'trustName': "Shri Baliraja Shikshan Sanstha, Someshwar's",
      'address': 'BUS STAND ROAD, PURNA-431511 TQ.PURNA DIST. PARBHANI',
      'contact':
          'Mob: 7620515721, 8007002174 / Ph: (02452) 254725 / Fax: (02452) 255088',
      'email': 'rpampp@gmail.com / www.rpayurvedcollege.org',
      'affiliation':
          '1) Recognized by NCISM, New Delhi | 2) Affiliated to Maharashtra University of Health Sciences, Nashik',
      'refNo': 'rpampp',
      'logoUrl': '',
      'planType': 'yearly',
      'isActive': true,
      'adminCreated': true,
    };

bool docMatchesOrg(Map<String, dynamic> data, String orgId) {
  final docOrg = (data['orgId'] ?? '').toString().trim();
  if (docOrg.isEmpty) return orgId == defaultOrgId;
  return docOrg == orgId;
}

class OrganizationSession {
  static String currentOrgId = defaultOrgId;
  static Map<String, dynamic> currentOrgData = defaultRpamOrgData();

  static void set(String orgId, Map<String, dynamic> data) {
    currentOrgId = orgId.trim().isEmpty ? defaultOrgId : orgId.trim();
    currentOrgData = <String, dynamic>{
      ...defaultRpamOrgData(),
      ...data,
      'orgId': currentOrgId,
    };
  }

  static void resetToDefault() {
    currentOrgId = defaultOrgId;
    currentOrgData = defaultRpamOrgData();
  }

  static String get orgName =>
      (currentOrgData['name'] ?? 'Ramrao Patil Ayurved Mahavidyalaya & Rugnalaya')
          .toString();

  static String get shortName {
    final s = (currentOrgData['shortName'] ?? '').toString().trim();
    return s.isNotEmpty ? s : 'RPAM MANAGER';
  }

  static String get logoUrl =>
      (currentOrgData['logoUrl'] ?? '').toString().trim();
}

class SubscriptionStatus {
  final bool isActive;
  final String planType;
  final DateTime? expiresAt;
  final bool isExpired;
  final int daysRemaining;
  final int hoursRemaining;
  final bool showCountdownWarning;

  const SubscriptionStatus({
    required this.isActive,
    required this.planType,
    required this.expiresAt,
    required this.isExpired,
    required this.daysRemaining,
    required this.hoursRemaining,
    required this.showCountdownWarning,
  });

  factory SubscriptionStatus.fromOrgData(Map<String, dynamic>? data) {
    if (data == null) {
      return const SubscriptionStatus(
        isActive: true,
        planType: 'yearly',
        expiresAt: null,
        isExpired: false,
        daysRemaining: 365,
        hoursRemaining: 365 * 24,
        showCountdownWarning: false,
      );
    }
    final active = data['isActive'] != false;
    final plan = (data['planType'] ?? 'trial').toString().toLowerCase();
    final ts = data['subscriptionExpiresAt'] as Timestamp?;
    final expiry = ts?.toDate();
    if (expiry == null) {
      return SubscriptionStatus(
        isActive: active,
        planType: plan,
        expiresAt: null,
        isExpired: !active,
        daysRemaining: active ? 365 : 0,
        hoursRemaining: active ? 365 * 24 : 0,
        showCountdownWarning: false,
      );
    }
    final diff = expiry.difference(DateTime.now());
    final expired = !active || diff.inSeconds <= 0;
    final days = expired ? 0 : ((diff.inSeconds + 86399) ~/ 86400);
    final hours = expired ? 0 : diff.inHours.clamp(0, 999999);
    final showWarn = !expired && (days <= 10 || plan == 'trial');
    return SubscriptionStatus(
      isActive: active,
      planType: plan,
      expiresAt: expiry,
      isExpired: expired,
      daysRemaining: days,
      hoursRemaining: hours,
      showCountdownWarning: showWarn,
    );
  }

  String get countdownHeadline {
    if (!isActive) {
      return 'Organization service is suspended. Please renew the app service.';
    }
    if (isExpired) {
      return 'Your subscription has expired! Please renew the app service.';
    }
    final dayWord = daysRemaining == 1 ? 'day' : 'days';
    if (planType == 'trial') {
      return '1-Day Free Trial: Your subscription expires in $daysRemaining $dayWord (${hoursRemaining}h left). Please renew the app service.';
    }
    return 'Your subscription expires in $daysRemaining $dayWord. Please renew the app service.';
  }

  String get shortBadge {
    if (!isActive) return 'SUSPENDED';
    if (isExpired) return 'EXPIRED';
    final dayWord = daysRemaining == 1 ? 'day' : 'days';
    if (planType == 'trial') return 'TRIAL • $daysRemaining $dayWord left';
    if (daysRemaining <= 10) return 'EXPIRES IN $daysRemaining $dayWord';
    return 'YEARLY • $daysRemaining $dayWord left';
  }
}

Future<void> ensureDefaultOrganizationExists() async {
  try {
    final ref = FirebaseFirestore.instance
        .collection('organizations')
        .doc(defaultOrgId);
    final snap = await ref.get().timeout(const Duration(seconds: 4));
    if (!snap.exists) {
      final now = DateTime.now();
      await ref.set({
        ...defaultRpamOrgData(),
        'trialStartedAt': Timestamp.fromDate(now),
        'subscriptionStartsAt': Timestamp.fromDate(now),
        'subscriptionExpiresAt':
            Timestamp.fromDate(now.add(const Duration(days: 365))),
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
  } catch (_) {}
}

const String cloudinaryCloudName = "gkzl6iaj";
const String cloudinaryUploadPreset = "lj2fcpqk";

const int currentAppBuild = 1;
const String githubLatestReleaseUrl =
    "https://api.github.com/repos/APKA_GITHUB_REPO_PATH/releases/latest";

const List<String> expenseCategories = <String>[
  'Lab & Chemicals',
  'Herbs & Pharmacy',
  'Hospital & OPD',
  'Stationery & Printing',
  'Equipment & Maintenance',
  'Seminar & Events',
  'Travel & TA/DA',
  'Office & Utility',
  'Miscellaneous',
];

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  try {
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );
  } catch (_) {}
  await _enforceStartupInactivityLogout();
  runApp(const RpamExpenseApp());
}

Future<void> _enforceStartupInactivityLogout() async {
  try {
    if (FirebaseAuth.instance.currentUser == null) return;
    final lastMs = await SavedCredentialsHelper.getLastActivityMs();
    if (lastMs != null) {
      final elapsed =
          DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(lastMs));
      if (elapsed >= appInactivityTimeout) {
        await FirebaseAuth.instance.signOut();
        await SavedCredentialsHelper.clearActivity();
        return;
      }
    }
    await SavedCredentialsHelper.touchActivity();
  } catch (_) {}
}

// ==================== SECURE CREDENTIAL STORAGE ====================
class SavedCredentialsHelper {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  static const _kEmail = 'rpam_saved_email';
  static const _kPassword = 'rpam_saved_password';
  static const _kRemember = 'rpam_remember_me';
  static const _kLastActivity = 'rpam_last_activity_ms';
  static const _kSelectedOrg = 'rpam_selected_org_id';

  static Future<void> saveSelectedOrgId(String orgId) async {
    try {
      await _storage.write(key: _kSelectedOrg, value: orgId);
    } catch (_) {}
  }

  static Future<String> loadSelectedOrgId() async {
    try {
      final v = await _storage.read(key: _kSelectedOrg);
      return (v == null || v.trim().isEmpty) ? defaultOrgId : v.trim();
    } catch (_) {
      return defaultOrgId;
    }
  }

  static Future<void> touchActivity([DateTime? at]) async {
    try {
      final ts = (at ?? DateTime.now()).millisecondsSinceEpoch.toString();
      await _storage.write(key: _kLastActivity, value: ts);
    } catch (_) {}
  }

  static Future<int?> getLastActivityMs() async {
    try {
      final raw = await _storage.read(key: _kLastActivity);
      if (raw == null || raw.isEmpty) return null;
      return int.tryParse(raw);
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearActivity() async {
    try {
      await _storage.delete(key: _kLastActivity);
    } catch (_) {}
  }

  static Future<({String email, String password, bool remember})> load() async {
    try {
      final email = (await _storage.read(key: _kEmail)) ?? '';
      final password = (await _storage.read(key: _kPassword)) ?? '';
      final rememberStr = await _storage.read(key: _kRemember);
      final remember = rememberStr == null ? true : rememberStr == 'true';
      return (email: email, password: password, remember: remember);
    } catch (_) {
      return (email: '', password: '', remember: true);
    }
  }

  static Future<void> save({
    required String email,
    required String password,
    required bool remember,
  }) async {
    try {
      await _storage.write(key: _kRemember, value: remember.toString());
      if (remember) {
        await _storage.write(key: _kEmail, value: email);
        await _storage.write(key: _kPassword, value: password);
      } else {
        await _storage.delete(key: _kEmail);
        await _storage.delete(key: _kPassword);
      }
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      await _storage.delete(key: _kEmail);
      await _storage.delete(key: _kPassword);
      await _storage.write(key: _kRemember, value: 'false');
    } catch (_) {}
  }
}

// ==================== AUTO-LOGOUT INACTIVITY WRAPPER ====================
class InactivityWrapper extends StatefulWidget {
  final Widget child;
  final Duration timeout;
  const InactivityWrapper({
    super.key,
    required this.child,
    this.timeout = appInactivityTimeout,
  });

  @override
  State<InactivityWrapper> createState() => _InactivityWrapperState();
}

class _InactivityWrapperState extends State<InactivityWrapper>
    with WidgetsBindingObserver {
  Timer? _watchdogTimer;
  StreamSubscription<User?>? _authSub;
  DateTime _lastActivity = DateTime.now();
  DateTime _lastPersistedAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _signingOut = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
    _authSub = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user != null) {
        _recordActivity(forcePersist: true);
      }
    });
    _recordActivity(forcePersist: true);
    _watchdogTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _checkInactivity(),
    );
  }

  bool _onKeyEvent(KeyEvent event) {
    _recordActivity();
    return false;
  }

  void _recordActivity({bool forcePersist = false}) {
    final now = DateTime.now();
    _lastActivity = now;
    if (FirebaseAuth.instance.currentUser != null &&
        (forcePersist ||
            now.difference(_lastPersistedAt) >= const Duration(seconds: 15))) {
      _lastPersistedAt = now;
      unawaited(SavedCredentialsHelper.touchActivity(now));
    }
  }

  Future<void> _checkInactivity({bool checkDisk = false}) async {
    if (_signingOut || FirebaseAuth.instance.currentUser == null) return;
    final now = DateTime.now();
    DateTime reference = _lastActivity;
    if (checkDisk) {
      final savedMs = await SavedCredentialsHelper.getLastActivityMs();
      if (savedMs != null) {
        final savedDt = DateTime.fromMillisecondsSinceEpoch(savedMs);
        if (savedDt.isBefore(reference)) {
          reference = savedDt;
        }
      }
    }
    if (now.difference(reference) >= widget.timeout) {
      await _handleTimeout();
    }
  }

  Future<void> _handleTimeout() async {
    if (_signingOut || FirebaseAuth.instance.currentUser == null) return;
    _signingOut = true;
    try {
      await FirebaseAuth.instance.signOut();
      await SavedCredentialsHelper.clearActivity();
      rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);
      rootScaffoldMessengerKey.currentState?.showSnackBar(
        const SnackBar(
          content: Text(
              'You have been logged out automatically due to inactivity.'),
          backgroundColor: Colors.orange,
        ),
      );
    } finally {
      _signingOut = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      if (FirebaseAuth.instance.currentUser != null) {
        unawaited(SavedCredentialsHelper.touchActivity(_lastActivity));
      }
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_checkInactivity(checkDisk: true));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    _authSub?.cancel();
    _watchdogTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _recordActivity(),
      onPointerMove: (_) => _recordActivity(),
      onPointerSignal: (_) => _recordActivity(),
      child: widget.child,
    );
  }
}

class RpamExpenseApp extends StatelessWidget {
  const RpamExpenseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RPAM MANAGER',
      navigatorKey: rootNavigatorKey,
      scaffoldMessengerKey: rootScaffoldMessengerKey,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1B5E20)),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF6F8F6),
        cardTheme: CardThemeData(
          elevation: 1.5,
          color: Colors.white,
          surfaceTintColor: Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      builder: (context, child) => InactivityWrapper(
        timeout: appInactivityTimeout,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const AuthGate(),
    );
  }
}

String formatDateTime(Timestamp? ts) {
  if (ts == null) return 'Just now';
  return DateFormat('dd MMM yyyy, hh:mm a').format(ts.toDate());
}

// ==================== USER PROFILE AVATAR WIDGET ====================
Widget buildUserAvatar({
  required String photoUrl,
  required String fallbackName,
  required Color bgColor,
  double radius = 18,
  IconData? fallbackIcon,
}) {
  if (photoUrl.isNotEmpty) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: bgColor,
      backgroundImage: NetworkImage(photoUrl),
      onBackgroundImageError: (_, __) {},
    );
  }
  final initial =
      fallbackName.trim().isNotEmpty ? fallbackName.trim()[0].toUpperCase() : '';
  return CircleAvatar(
    radius: radius,
    backgroundColor: bgColor,
    child: fallbackIcon != null && initial.isEmpty
        ? Icon(fallbackIcon, color: Colors.white, size: radius)
        : Text(
            initial.isNotEmpty ? initial : 'U',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: radius * 0.85,
            ),
          ),
  );
}

// ==================== SMART BAMS DEPARTMENT ICON & COLOR ====================
IconData getDepartmentIcon(String deptName) {
  final d = deptName.toLowerCase();
  if (d.contains('rachana') || d.contains('anatomy')) {
    return Icons.accessibility_new_rounded;
  }
  if (d.contains('kriya') || d.contains('physio')) {
    return Icons.monitor_heart_rounded;
  }
  if (d.contains('dravya') || d.contains('herb') || d.contains('rasashastra')) {
    return Icons.eco_rounded;
  }
  if (d.contains('pharmacy') || d.contains('bhaishajya')) {
    return Icons.local_pharmacy_rounded;
  }
  if (d.contains('hospital') ||
      d.contains('opd') ||
      d.contains('ipd') ||
      d.contains('rugnalaya')) {
    return Icons.local_hospital_rounded;
  }
  if (d.contains('kaya') || d.contains('chikitsa') || d.contains('rog')) {
    return Icons.medical_services_rounded;
  }
  if (d.contains('panchakarma')) return Icons.spa_rounded;
  if (d.contains('shalya') || d.contains('shalakya')) {
    return Icons.healing_rounded;
  }
  if (d.contains('prasuti') || d.contains('stri') || d.contains('kaumar')) {
    return Icons.child_care_rounded;
  }
  if (d.contains('library') || d.contains('samhita')) {
    return Icons.menu_book_rounded;
  }
  if (d.contains('account') || d.contains('finance')) {
    return Icons.account_balance_rounded;
  }
  if (d.contains('office') || d.contains('admin')) {
    return Icons.admin_panel_settings_rounded;
  }
  if (d.contains('lab')) return Icons.science_rounded;
  return Icons.apartment_rounded;
}

Color getDepartmentColor(String deptName) {
  const colors = <Color>[
    Color(0xFF1B5E20),
    Color(0xFF0D47A1),
    Color(0xFF6A1B9A),
    Color(0xFF00695C),
    Color(0xFFAD1457),
    Color(0xFFE65100),
    Color(0xFF283593),
  ];
  return colors[deptName.hashCode.abs() % colors.length];
}

// ==================== LOGIN AUDIT LOGGER (NON-BLOCKING BACKGROUND) ====================
Future<void> recordUserLoginAudit(User user, ExpenseRecord userData) async {
  try {
    String ipAddress = 'Unavailable';
    try {
      final res = await http
          .get(Uri.parse('https://api.ipify.org?format=json'))
          .timeout(const Duration(seconds: 2));
      if (res.statusCode == 200) {
        final map = json.decode(res.body) as ExpenseRecord;
        ipAddress = (map['ip'] ?? 'Unavailable').toString();
      }
    } catch (_) {}

    String deviceInfo = 'Unknown Device';
    if (kIsWeb) {
      deviceInfo = 'Web Browser / Laptop';
    } else {
      try {
        deviceInfo =
            '${Platform.operatingSystem.toUpperCase()} (${Platform.localHostname})';
      } catch (_) {
        deviceInfo = 'Mobile Device';
      }
    }

    final now = FieldValue.serverTimestamp();
    await Future.wait([
      FirebaseFirestore.instance.collection('users').doc(user.uid).update({
        'lastLoginAt': now,
        'lastDevice': deviceInfo,
        'lastIp': ipAddress,
      }),
      FirebaseFirestore.instance.collection('login_logs').add({
        'orgId': (userData['orgId'] ?? OrganizationSession.currentOrgId).toString(),
        'uid': user.uid,
        'name': userData['name'] ?? '',
        'email': userData['email'] ?? user.email ?? '',
        'role': userData['role'] ?? '',
        'department': userData['department'] ?? '',
        'device': deviceInfo,
        'ipAddress': ipAddress,
        'loginAt': now,
      }),
    ]);
  } catch (_) {}
}

Future<void> recordLoginAuditInBackground(User user) async {
  try {
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .get();
    if (doc.exists && doc.data() != null) {
      await recordUserLoginAudit(user, doc.data()!);
    }
  } catch (_) {}
}

// ==================== OFFICIAL COLLEGE LETTERHEAD FOR PDF/EXCEL/CSV ====================
Future<pw.Widget> buildPdfLetterhead(
  String reportTitle, {
  Map<String, dynamic>? orgData,
}) async {
  final org = orgData ?? OrganizationSession.currentOrgData;
  final trustName = (org['trustName'] ?? '').toString().trim();
  final collegeName = (org['name'] ?? 'RPAM MANAGER').toString().trim();
  final address = (org['address'] ?? '').toString().trim();
  final contact = (org['contact'] ?? '').toString().trim();
  final email = (org['email'] ?? '').toString().trim();
  final affiliation = (org['affiliation'] ?? '').toString().trim();
  final refNo = (org['refNo'] ?? 'rpampp').toString().trim();
  final logoUrl = (org['logoUrl'] ?? '').toString().trim();

  pw.MemoryImage logoImage;
  Uint8List? remoteLogoBytes;
  if (logoUrl.isNotEmpty) {
    try {
      final res = await http
          .get(Uri.parse(logoUrl))
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        remoteLogoBytes = res.bodyBytes;
      }
    } catch (_) {}
  }
  if (remoteLogoBytes != null) {
    logoImage = pw.MemoryImage(remoteLogoBytes);
  } else {
    final logoBytes = await rootBundle.load('assets/logo.png');
    logoImage = pw.MemoryImage(logoBytes.buffer.asUint8List());
  }

  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.center,
    children: [
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Image(logoImage, width: 65, height: 65),
          pw.SizedBox(width: 10),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                if (trustName.isNotEmpty)
                  pw.Text(
                    trustName,
                    style: const pw.TextStyle(fontSize: 10),
                    textAlign: pw.TextAlign.center,
                  ),
                pw.Text(
                  collegeName.toUpperCase(),
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    fontSize: 14,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColor.fromHex('#8B0000'),
                  ),
                ),
                if (address.isNotEmpty)
                  pw.Text(
                    address,
                    style: const pw.TextStyle(fontSize: 8),
                    textAlign: pw.TextAlign.center,
                  ),
                if (contact.isNotEmpty)
                  pw.Text(
                    contact,
                    style: const pw.TextStyle(fontSize: 8),
                    textAlign: pw.TextAlign.center,
                  ),
                if (email.isNotEmpty)
                  pw.Text(
                    email,
                    style: const pw.TextStyle(fontSize: 8),
                    textAlign: pw.TextAlign.center,
                  ),
              ],
            ),
          ),
        ],
      ),
      pw.SizedBox(height: 4),
      pw.Divider(thickness: 1),
      if (affiliation.isNotEmpty) ...[
        pw.Text(
          affiliation,
          style: const pw.TextStyle(fontSize: 8),
          textAlign: pw.TextAlign.center,
        ),
        pw.Divider(thickness: 1),
      ],
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('RefNo: ${refNo.isNotEmpty ? refNo : '-'}',
              style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
          pw.Text(
              'Date: ${DateFormat('dd/MM/yyyy').format(DateTime.now())}',
              style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
        ],
      ),
      pw.SizedBox(height: 8),
      pw.Text(reportTitle,
          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 8),
    ],
  );
}

void appendExcelLetterhead(
  xl.Sheet sheet,
  String reportTitle, {
  Map<String, dynamic>? orgData,
}) {
  final org = orgData ?? OrganizationSession.currentOrgData;
  final trustName = (org['trustName'] ?? '').toString().trim();
  final collegeName = (org['name'] ?? 'RPAM MANAGER').toString().trim();
  final address = (org['address'] ?? '').toString().trim();
  final contact = (org['contact'] ?? '').toString().trim();
  final email = (org['email'] ?? '').toString().trim();
  final affiliation = (org['affiliation'] ?? '').toString().trim();
  final refNo = (org['refNo'] ?? 'rpampp').toString().trim();

  final headerLine = trustName.isNotEmpty
      ? '$trustName - ${collegeName.toUpperCase()}'
      : collegeName.toUpperCase();
  sheet.appendRow([xl.TextCellValue(headerLine)]);
  final infoParts = [address, contact, email].where((s) => s.isNotEmpty).join(' | ');
  if (infoParts.isNotEmpty) {
    sheet.appendRow([xl.TextCellValue(infoParts)]);
  }
  if (affiliation.isNotEmpty) {
    sheet.appendRow([xl.TextCellValue(affiliation)]);
  }
  sheet.appendRow([
    xl.TextCellValue(
        'RefNo: $refNo | Date: ${DateFormat('dd/MM/yyyy').format(DateTime.now())} | $reportTitle')
  ]);
  sheet.appendRow([xl.TextCellValue('')]);
}

String csvLetterheadHeader(String reportTitle, {Map<String, dynamic>? orgData}) {
  final org = orgData ?? OrganizationSession.currentOrgData;
  final collegeName = (org['name'] ?? 'RPAM MANAGER').toString().trim();
  final address = (org['address'] ?? '').toString().trim();
  final refNo = (org['refNo'] ?? 'rpampp').toString().trim();
  return '"$collegeName"\n"$address"\n"RefNo: $refNo | Date: ${DateFormat('dd/MM/yyyy').format(DateTime.now())} | $reportTitle"\n\n';
}

// ==================== STATUS CHIP & RECEIPT DIALOG ====================
Widget buildStatusBadge(String status) {
  Color bg = Colors.grey.shade200;
  Color fg = Colors.black87;
  String label = status.toUpperCase();

  if (status == 'pending_admin') {
    bg = Colors.orange.shade100;
    fg = Colors.orange.shade900;
    label = 'PENDING ADMIN';
  } else if (status == 'approved_admin') {
    bg = Colors.blue.shade100;
    fg = Colors.blue.shade900;
    label = 'APPROVED BY ADMIN';
  } else if (status == 'paid') {
    bg = Colors.green.shade100;
    fg = Colors.green.shade900;
    label = 'PAID';
  } else if (status == 'rejected') {
    bg = Colors.red.shade100;
    fg = Colors.red.shade900;
    label = 'REJECTED BY ADMIN';
  } else if (status == 'rejected_accountant') {
    bg = Colors.deepOrange.shade100;
    fg = Colors.deepOrange.shade900;
    label = 'REJECTED BY ACCOUNTANT';
  }

  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      label,
      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: fg),
    ),
  );
}

Future<bool> confirmAndDeleteReceipt(
  BuildContext context,
  DocumentReference expenseRef,
  String title,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.delete_forever, color: Colors.red),
          SizedBox(width: 8),
          Expanded(child: Text('Delete Receipt')),
        ],
      ),
      content: Text(
        'Are you sure you want to permanently delete the receipt for "$title"?\n\nThe expense record will remain intact; only the receipt image will be removed.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.red,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.pop(ctx, true),
          icon: const Icon(Icons.delete, size: 18),
          label: const Text('Delete'),
        ),
      ],
    ),
  );

  if (confirmed != true) return false;

  try {
    final currentUser = FirebaseAuth.instance.currentUser;
    await expenseRef.update({
      'receiptUrl': '',
      'receiptDeletedAt': FieldValue.serverTimestamp(),
      'receiptDeletedBy': currentUser?.email ?? currentUser?.uid ?? 'admin',
    });
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Receipt deleted successfully.'),
          backgroundColor: Colors.green,
        ),
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Receipt delete error: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
    return false;
  }
}

void showReceiptDialog(
  BuildContext context,
  String imageUrl,
  String title, {
  DocumentReference? expenseRef,
  bool canDelete = false,
}) {
  final trimmedUrl = imageUrl.trim();
  if (trimmedUrl.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('No receipt is available for this expense.')),
    );
    return;
  }
  bool downloading = false;
  bool deleting = false;
  showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AlertDialog(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 380),
              child: InteractiveViewer(
                child: Image.network(
                  trimmedUrl,
                  loadingBuilder: (c, child, prog) => prog == null
                      ? child
                      : const Padding(
                          padding: EdgeInsets.all(24),
                          child: CircularProgressIndicator(),
                        ),
                  errorBuilder: (c, e, s) =>
                      const Text('Unable to load receipt image.'),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (downloading || deleting) const LinearProgressIndicator(),
          ],
        ),
        actions: [
          if (canDelete && expenseRef != null)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('Delete'),
              onPressed: (downloading || deleting)
                  ? null
                  : () async {
                      setDialogState(() => deleting = true);
                      final deleted = await confirmAndDeleteReceipt(
                        context,
                        expenseRef,
                        title,
                      );
                      if (deleted && ctx.mounted) {
                        Navigator.pop(ctx);
                      } else if (ctx.mounted) {
                        setDialogState(() => deleting = false);
                      }
                    },
            ),
          TextButton(
            onPressed:
                (downloading || deleting) ? null : () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.download),
            label: const Text('Download / Share'),
            onPressed: (downloading || deleting)
                ? null
                : () async {
                    setDialogState(() => downloading = true);
                    try {
                      final response = await http.get(Uri.parse(trimmedUrl));
                      if (response.statusCode != 200) {
                        throw Exception('HTTP ${response.statusCode}');
                      }
                      final dir = await getTemporaryDirectory();
                      final cleanName =
                          title.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');
                      final file = File(
                          '${dir.path}/Receipt_${cleanName}_${DateTime.now().millisecondsSinceEpoch}.jpg');
                      await file.writeAsBytes(response.bodyBytes);
                      await Share.shareXFiles(
                        [XFile(file.path)],
                        text: 'RPAM Receipt: $title',
                      );
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Download error: $e')),
                        );
                      }
                    } finally {
                      if (ctx.mounted) {
                        setDialogState(() => downloading = false);
                      }
                    }
                  },
          ),
        ],
      ),
    ),
  );
}

// ==================== GRAPHICAL BAR & STAT WIDGETS ====================
class GraphicalBreakdownCard extends StatelessWidget {
  final String heading;
  final Map<String, double> values;
  final List<Color> palette;
  final double? customTotal;

  const GraphicalBreakdownCard({
    super.key,
    required this.heading,
    required this.values,
    required this.palette,
    this.customTotal,
  });

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) return const SizedBox.shrink();
    final double maxVal =
        values.values.fold<double>(0, (m, v) => v > m ? v : m);
    final double totalVal =
        customTotal ?? values.values.fold<double>(0, (sum, v) => sum + v);
    final entries = values.entries.toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.bar_chart_rounded, color: Color(0xFF1B5E20)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    heading,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ),
                Text(
                  'Total: Rs.${totalVal.toStringAsFixed(0)}',
                  style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Colors.black54),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...List.generate(entries.length, (i) {
              final e = entries[i];
              final ratio =
                  maxVal > 0 ? (e.value / maxVal).clamp(0.0, 1.0) : 0.0;
              final pct = totalVal > 0
                  ? ((e.value / totalVal) * 100).clamp(0, 100).toStringAsFixed(0)
                  : '0';
              final barColor = palette[i % palette.length];
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            e.key,
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w600),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          'Rs.${e.value.toStringAsFixed(0)} ($pct%)',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: barColor),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 10,
                        backgroundColor: barColor.withValues(alpha: 0.15),
                        valueColor: AlwaysStoppedAnimation<Color>(barColor),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

class GradientStatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final List<Color> colors;

  const GradientStatCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: colors.first.withValues(alpha: 0.28),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Colors.white, size: 22),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            title,
            style: const TextStyle(color: Colors.white70, fontSize: 11),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

String getCurrentAndroidAbi() {
  if (kIsWeb) return '';
  switch (Abi.current()) {
    case Abi.androidArm64:
      return 'arm64-v8a';
    case Abi.androidArm:
      return 'armeabi-v7a';
    case Abi.androidX64:
      return 'x86_64';
    case Abi.androidIA32:
      return 'x86';
    default:
      return 'arm64-v8a';
  }
}

String formatBytesToMb(int bytes) {
  if (bytes <= 0) return '';
  final mb = bytes / (1024 * 1024);
  return '${mb.toStringAsFixed(1)} MB';
}

// ==================== ON-DEVICE INCREMENTAL DELTA PATCHER (RPAMPAT1) ====================
class RpamDeltaPatcher {
  static const MethodChannel _channel =
      MethodChannel('com.rpam.expensesmanager/updater');

  static Future<String?> getInstalledApkPath() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final path = await _channel.invokeMethod<String>('getInstalledApkPath');
      if (path != null && path.isNotEmpty && await File(path).exists()) {
        return path;
      }
    } catch (_) {}
    return null;
  }

  static Future<void> applyPatchInIsolate({
    required String oldApkPath,
    required String patchPath,
    required String outApkPath,
  }) async {
    await Isolate.run(() {
      _applyPatchSync(
        oldApkPath: oldApkPath,
        patchPath: patchPath,
        outApkPath: outApkPath,
      );
    });
  }

  static int _offtin(Uint8List b, int offset) {
    int y = b[offset + 7] & 0x7F;
    for (int i = 6; i >= 0; i--) {
      y = (y << 8) | b[offset + i];
    }
    if ((b[offset + 7] & 0x80) != 0) {
      y = -y;
    }
    return y;
  }

  static bool _bytesEqual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static void _applyPatchSync({
    required String oldApkPath,
    required String patchPath,
    required String outApkPath,
  }) {
    final oldBytes = File(oldApkPath).readAsBytesSync();
    final patchBytes = File(patchPath).readAsBytesSync();

    if (patchBytes.length < 112) {
      throw Exception('Incremental patch file is truncated.');
    }
    final magic = ascii.decode(patchBytes.sublist(0, 8), allowInvalid: true);
    if (magic != 'RPAMPAT1') {
      throw Exception('Unsupported incremental patch format.');
    }

    final header = ByteData.sublistView(patchBytes, 0, 112);
    final oldSize = header.getUint64(8, Endian.little);
    final newSize = header.getUint64(16, Endian.little);
    final ctrlCompLen = header.getUint64(24, Endian.little);
    final diffCompLen = header.getUint64(32, Endian.little);
    final extraCompLen = header.getUint64(40, Endian.little);

    final expectedOldSha = patchBytes.sublist(48, 80);
    final expectedNewSha = patchBytes.sublist(80, 112);

    if (oldBytes.length != oldSize) {
      throw Exception(
          'Installed APK size (${oldBytes.length}) does not match patch base ($oldSize).');
    }
    final actualOldSha = crypto.sha256.convert(oldBytes).bytes;
    if (!_bytesEqual(actualOldSha, expectedOldSha)) {
      throw Exception('Installed APK checksum does not match patch base.');
    }

    int pos = 112;
    if (pos + ctrlCompLen + diffCompLen + extraCompLen > patchBytes.length) {
      throw Exception('Incremental patch payload is incomplete.');
    }
    final ctrl = Uint8List.fromList(
      zlib.decode(patchBytes.sublist(pos, pos + ctrlCompLen)),
    );
    pos += ctrlCompLen;
    final diff = Uint8List.fromList(
      zlib.decode(patchBytes.sublist(pos, pos + diffCompLen)),
    );
    pos += diffCompLen;
    final extra = Uint8List.fromList(
      zlib.decode(patchBytes.sublist(pos, pos + extraCompLen)),
    );

    final out = Uint8List(newSize);
    int oldPos = 0;
    int newPos = 0;
    int ctrlPos = 0;
    int diffPos = 0;
    int extraPos = 0;

    while (newPos < newSize) {
      if (ctrlPos + 24 > ctrl.length) {
        throw Exception('Corrupt patch control stream.');
      }
      final addLen = _offtin(ctrl, ctrlPos);
      ctrlPos += 8;
      final copyLen = _offtin(ctrl, ctrlPos);
      ctrlPos += 8;
      final seekLen = _offtin(ctrl, ctrlPos);
      ctrlPos += 8;

      if (addLen < 0 ||
          copyLen < 0 ||
          newPos + addLen + copyLen > newSize ||
          diffPos + addLen > diff.length ||
          extraPos + copyLen > extra.length) {
        throw Exception('Patch bounds check failed.');
      }

      for (int i = 0; i < addLen; i++) {
        final oldIdx = oldPos + i;
        final ob = (oldIdx >= 0 && oldIdx < oldSize) ? oldBytes[oldIdx] : 0;
        out[newPos + i] = (diff[diffPos + i] + ob) & 0xFF;
      }
      newPos += addLen;
      oldPos += addLen;
      diffPos += addLen;

      if (copyLen > 0) {
        out.setRange(newPos, newPos + copyLen, extra, extraPos);
        newPos += copyLen;
        extraPos += copyLen;
      }
      oldPos += seekLen;
    }

    final actualNewSha = crypto.sha256.convert(out).bytes;
    if (!_bytesEqual(actualNewSha, expectedNewSha)) {
      throw Exception('Rebuilt APK checksum verification failed.');
    }

    final tmpOut = File('$outApkPath.patched');
    tmpOut.writeAsBytesSync(out, flush: true);
    final finalOut = File(outApkPath);
    if (finalOut.existsSync()) {
      finalOut.deleteSync();
    }
    tmpOut.renameSync(outApkPath);
  }
}

// ==================== IN-APP FAST APK / INCREMENTAL PATCH UPDATE DIALOG ====================
class AppUpdateDialog extends StatefulWidget {
  final int latestBuild;
  final String downloadUrl;
  final int expectedBytes;
  final String patchUrl;
  final int patchBytes;
  final String deviceAbi;
  final String releaseNotes;

  const AppUpdateDialog({
    super.key,
    required this.latestBuild,
    required this.downloadUrl,
    required this.expectedBytes,
    this.patchUrl = '',
    this.patchBytes = 0,
    required this.deviceAbi,
    required this.releaseNotes,
  });

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  bool _downloading = false;
  bool _patching = false;
  bool _readyToInstall = false;
  double _progress = 0;
  int _totalBytes = 0;
  String _statusText = '';
  String? _errorText;
  String? _downloadedPath;
  String? _installedApkPath;
  http.Client? _httpClient;

  bool get _canUseIncrementalPatch =>
      widget.patchUrl.isNotEmpty &&
      _installedApkPath != null &&
      _installedApkPath!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _totalBytes =
        widget.patchBytes > 0 ? widget.patchBytes : widget.expectedBytes;
    _initUpdateState();
  }

  Future<void> _initUpdateState() async {
    final installedPath = await RpamDeltaPatcher.getInstalledApkPath();
    if (mounted) {
      setState(() {
        _installedApkPath = installedPath;
        _totalBytes = _canUseIncrementalPatch && widget.patchBytes > 0
            ? widget.patchBytes
            : widget.expectedBytes;
      });
    }
    await _checkCachedApk();
  }

  @override
  void dispose() {
    _httpClient?.close();
    super.dispose();
  }

  Future<File> _getTargetApkFile() async {
    final dir = await getTemporaryDirectory();
    return File('${dir.path}/rpam_update_build_${widget.latestBuild}.apk');
  }

  Future<void> _cleanupOldCachedApks(Directory dir, String keepName) async {
    try {
      await for (final entity in dir.list()) {
        if (entity is File) {
          final name = entity.path.split(Platform.pathSeparator).last;
          if ((name.startsWith('rpam_update_build_') &&
                  name.endsWith('.apk') &&
                  name != keepName) ||
              name.endsWith('.rpampatch')) {
            await entity.delete();
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _checkCachedApk() async {
    try {
      final file = await _getTargetApkFile();
      if (await file.exists()) {
        final len = await file.length();
        final validSize = widget.expectedBytes > 0
            ? len == widget.expectedBytes
            : len > 5 * 1024 * 1024;
        if (validSize && mounted) {
          setState(() {
            _downloadedPath = file.path;
            _readyToInstall = true;
            _totalBytes = len;
            _progress = 1.0;
            _statusText =
                'Update already ready (${formatBytesToMb(len)}). Tap Install Now.';
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _installApk(String path) async {
    setState(() {
      _errorText = null;
      _statusText = 'Opening Android installer...';
    });
    final res = await OpenFilex.open(
      path,
      type: 'application/vnd.android.package-archive',
    );
    if (!mounted) return;
    if (res.type != ResultType.done) {
      setState(() {
        _errorText =
            'Installer could not start (${res.message}). If Android asked for "Install unknown apps" permission, enable it and tap Install Now again — no re-download needed.';
      });
    } else {
      setState(() {
        _statusText =
            'Installer opened. If Android asked for install permission first, tap Install Now again (already ready).';
      });
    }
  }

  Future<void> _streamDownloadToFile({
    required http.Client client,
    required String url,
    required int expectedSize,
    required File destination,
    required String label,
  }) async {
    final partFile = File('${destination.path}.part');
    if (await partFile.exists()) {
      await partFile.delete();
    }
    IOSink? sink;
    try {
      final req = http.Request('GET', Uri.parse(url));
      final streamedRes =
          await client.send(req).timeout(const Duration(seconds: 20));
      if (streamedRes.statusCode != 200) {
        throw Exception('Server returned HTTP ${streamedRes.statusCode}');
      }

      final contentLength = streamedRes.contentLength ?? expectedSize;
      if (mounted) {
        setState(() {
          _totalBytes = contentLength > 0 ? contentLength : expectedSize;
          _progress = 0;
          _statusText = 'Downloading $label...';
        });
      }

      sink = partFile.openWrite();
      int received = 0;
      final sw = Stopwatch()..start();
      int lastUiUpdateMs = 0;

      await for (final chunk in streamedRes.stream) {
        sink.add(chunk);
        received += chunk.length;
        final elapsedMs = sw.elapsedMilliseconds;
        if (elapsedMs - lastUiUpdateMs >= 150 && mounted) {
          lastUiUpdateMs = elapsedMs;
          final speedMbps = elapsedMs > 0
              ? (received / (1024 * 1024)) / (elapsedMs / 1000.0)
              : 0.0;
          setState(() {
            _progress =
                _totalBytes > 0 ? (received / _totalBytes).clamp(0.0, 1.0) : 0.0;
            final pct = (_progress * 100).toStringAsFixed(0);
            _statusText = _totalBytes > 0
                ? 'Downloading $label $pct% (${formatBytesToMb(received)} / ${formatBytesToMb(_totalBytes)}) • ${speedMbps.toStringAsFixed(1)} MB/s'
                : 'Downloaded ${formatBytesToMb(received)} • ${speedMbps.toStringAsFixed(1)} MB/s';
          });
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (await destination.exists()) {
        await destination.delete();
      }
      await partFile.rename(destination.path);
    } catch (_) {
      try {
        await sink?.close();
        if (await partFile.exists()) {
          await partFile.delete();
        }
      } catch (_) {}
      rethrow;
    }
  }

  Future<void> _downloadAndInstall() async {
    if (_readyToInstall && _downloadedPath != null) {
      await _installApk(_downloadedPath!);
      return;
    }

    setState(() {
      _downloading = true;
      _patching = false;
      _errorText = null;
      _progress = 0;
      _statusText = 'Connecting to update server...';
    });

    final client = http.Client();
    _httpClient = client;

    try {
      final targetFile = await _getTargetApkFile();
      unawaited(
        _cleanupOldCachedApks(
          targetFile.parent,
          'rpam_update_build_${widget.latestBuild}.apk',
        ),
      );

      bool builtViaPatch = false;
      if (_canUseIncrementalPatch) {
        final patchFile = File(
            '${targetFile.parent.path}/rpam_patch_build_${widget.latestBuild}.rpampatch');
        try {
          await _streamDownloadToFile(
            client: client,
            url: widget.patchUrl,
            expectedSize: widget.patchBytes,
            destination: patchFile,
            label: 'incremental patch',
          );
          if (mounted) {
            setState(() {
              _patching = true;
              _statusText = 'Applying incremental patch & verifying APK...';
            });
          }
          await RpamDeltaPatcher.applyPatchInIsolate(
            oldApkPath: _installedApkPath!,
            patchPath: patchFile.path,
            outApkPath: targetFile.path,
          );
          if (await patchFile.exists()) {
            await patchFile.delete();
          }
          builtViaPatch = true;
        } catch (patchErr) {
          try {
            if (await patchFile.exists()) {
              await patchFile.delete();
            }
          } catch (_) {}
          if (mounted) {
            setState(() {
              _patching = false;
              _progress = 0;
              _statusText =
                  'Patch fallback ($patchErr) — downloading compact APK...';
            });
          }
        }
      }

      if (!builtViaPatch) {
        await _streamDownloadToFile(
          client: client,
          url: widget.downloadUrl,
          expectedSize: widget.expectedBytes,
          destination: targetFile,
          label: 'compact update',
        );
      }

      if (!mounted) return;
      setState(() {
        _downloading = false;
        _patching = false;
        _readyToInstall = true;
        _downloadedPath = targetFile.path;
        _progress = 1.0;
        _statusText = builtViaPatch
            ? 'Incremental patch applied! Launching installer...'
            : 'Download complete! Launching installer...';
      });

      await _installApk(targetFile.path);
    } catch (e) {
      if (mounted) {
        setState(() {
          _downloading = false;
          _patching = false;
          _errorText = 'Update error: $e';
          _statusText = '';
        });
      }
    } finally {
      client.close();
      _httpClient = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final usePatch = _canUseIncrementalPatch && !_readyToInstall;
    final activeBytes = usePatch && widget.patchBytes > 0
        ? widget.patchBytes
        : _totalBytes;
    final sizeLabel = formatBytesToMb(activeBytes);
    final fullLabel = formatBytesToMb(widget.expectedBytes);
    final savedPct = (usePatch &&
            widget.patchBytes > 0 &&
            widget.expectedBytes > widget.patchBytes)
        ? ((1.0 - (widget.patchBytes / widget.expectedBytes)) * 100).round()
        : 0;
    final sizeLine = usePatch && sizeLabel.isNotEmpty
        ? 'Incremental Patch: $sizeLabel${savedPct > 0 ? ' ($savedPct% smaller than $fullLabel)' : ''}'
        : (sizeLabel.isNotEmpty
            ? 'Compact Size: $sizeLabel (${widget.deviceAbi})'
            : 'Architecture: ${widget.deviceAbi}');

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.system_update, color: Color(0xFF1B5E20)),
          SizedBox(width: 8),
          Expanded(child: Text('App Update Available')),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Build #${widget.latestBuild} is ready ($sizeLine).',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
          if (usePatch) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF81C784)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.bolt_rounded, size: 15, color: Color(0xFF1B5E20)),
                  SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'Fast Incremental Patch Mode Active',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1B5E20),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            widget.releaseNotes,
            style: const TextStyle(fontSize: 12.5, color: Colors.black87),
          ),
          if (_downloading || _patching || _statusText.isNotEmpty) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(
              value: _patching || (_downloading && _totalBytes <= 0)
                  ? null
                  : _progress,
              minHeight: 8,
              borderRadius: BorderRadius.circular(6),
            ),
            const SizedBox(height: 6),
            Text(
              _statusText,
              style: const TextStyle(fontSize: 11.5, color: Colors.black54),
            ),
          ],
          if (_errorText != null) ...[
            const SizedBox(height: 10),
            Text(
              _errorText!,
              style: const TextStyle(fontSize: 11.5, color: Colors.red),
            ),
          ],
        ],
      ),
      actions: [
        if (_errorText != null)
          TextButton(
            onPressed: () async {
              final uri = Uri.parse(widget.downloadUrl);
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            },
            child: const Text('Browser'),
          ),
        TextButton(
          onPressed: () {
            _httpClient?.close();
            Navigator.pop(context);
          },
          child: Text(_downloading ? 'Cancel' : 'Later'),
        ),
        FilledButton.icon(
          icon: Icon(
            _readyToInstall
                ? Icons.install_mobile
                : (usePatch ? Icons.bolt_rounded : Icons.download),
            size: 18,
          ),
          label: Text(_patching
              ? 'Patching...'
              : _downloading
                  ? 'Downloading...'
                  : _readyToInstall
                      ? 'Install Now'
                      : (usePatch
                          ? 'Download Patch & Install'
                          : 'Download & Install')),
          onPressed: (_downloading || _patching) ? null : _downloadAndInstall,
        ),
      ],
    );
  }
}

// ==================== AUTH GATE WITH FAST CACHED PROFILE & AUTO-UPDATE CHECK ====================
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _updateCheckStarted = false;
  String? _cachedUid;
  Stream<DocumentSnapshot>? _userDocStream;
  String? _cachedOrgId;
  Stream<DocumentSnapshot>? _orgDocStream;

  @override
  void initState() {
    super.initState();
    unawaited(ensureDefaultOrganizationExists());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_updateCheckStarted) {
        _updateCheckStarted = true;
        unawaited(_checkForAppUpdate());
      }
    });
  }

  Stream<DocumentSnapshot> _getUserStream(String uid) {
    if (_cachedUid != uid || _userDocStream == null) {
      _cachedUid = uid;
      _userDocStream = FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .snapshots();
    }
    return _userDocStream!;
  }

  Stream<DocumentSnapshot> _getOrgStream(String orgId) {
    if (_cachedOrgId != orgId || _orgDocStream == null) {
      _cachedOrgId = orgId;
      _orgDocStream = FirebaseFirestore.instance
          .collection('organizations')
          .doc(orgId)
          .snapshots();
    }
    return _orgDocStream!;
  }

  Future<void> _checkForAppUpdate() async {
    try {
      int latestBuild = currentAppBuild;
      String downloadUrl = '';
      int expectedBytes = 0;
      String patchUrl = '';
      int patchBytes = 0;
      final deviceAbi = getCurrentAndroidAbi();
      String releaseNotes =
          'A new version of RPAM MANAGER with improvements is available.';

      DocumentSnapshot<Map<String, dynamic>>? cfgDoc;
      try {
        cfgDoc = await FirebaseFirestore.instance
            .collection('app_config')
            .doc('version')
            .get()
            .timeout(const Duration(seconds: 3));
      } catch (_) {}

      if (cfgDoc != null && cfgDoc.exists && cfgDoc.data() != null) {
        final data = cfgDoc.data()!;
        latestBuild =
            ((data['latest_build'] ?? currentAppBuild) as num).toInt();
        final abiField = deviceAbi == 'armeabi-v7a'
            ? 'apk_url_armeabi'
            : deviceAbi == 'x86_64'
                ? 'apk_url_x86_64'
                : 'apk_url_arm64';
        downloadUrl =
            (data[abiField] ?? data['apk_url'] ?? '').toString().trim();
        expectedBytes = ((data['apk_size'] ?? 0) as num).toInt();
        releaseNotes = (data['notes'] ?? releaseNotes).toString();
      } else {
        final res = await http
            .get(Uri.parse(githubLatestReleaseUrl))
            .timeout(const Duration(seconds: 4));
        if (res.statusCode == 200) {
          final map = json.decode(res.body) as ExpenseRecord;
          final tag = (map['tag_name'] ?? '').toString().trim();
          final buildMatch = RegExp(r'(\d+)$').firstMatch(tag);
          if (buildMatch != null) {
            latestBuild =
                int.tryParse(buildMatch.group(1) ?? '') ?? currentAppBuild;
          }
          final assets = (map['assets'] as List<dynamic>?) ?? <dynamic>[];
          if (assets.isNotEmpty) {
            ExpenseRecord? matchedAbiAsset;
            ExpenseRecord? fallbackApkAsset;
            final expectedPatchName =
                'patch-from-$currentAppBuild-to-$latestBuild-$deviceAbi.rpampatch'
                    .toLowerCase();

            for (final raw in assets) {
              final asset = raw as ExpenseRecord;
              final name = (asset['name'] ?? '').toString().toLowerCase();
              if (deviceAbi.isNotEmpty && name == expectedPatchName) {
                patchUrl = (asset['browser_download_url'] ?? '').toString();
                patchBytes = ((asset['size'] ?? 0) as num).toInt();
                continue;
              }
              if (!name.endsWith('.apk')) continue;
              fallbackApkAsset ??= asset;
              if (deviceAbi.isNotEmpty && name.contains(deviceAbi)) {
                matchedAbiAsset = asset;
              }
            }

            final selectedAsset = matchedAbiAsset ??
                fallbackApkAsset ??
                (assets.first as ExpenseRecord);
            downloadUrl =
                (selectedAsset['browser_download_url'] ?? '').toString();
            expectedBytes = ((selectedAsset['size'] ?? 0) as num).toInt();
          }
        }
      }

      if (latestBuild > currentAppBuild && downloadUrl.isNotEmpty && mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (_) => AppUpdateDialog(
            latestBuild: latestBuild,
            downloadUrl: downloadUrl,
            expectedBytes: expectedBytes,
            patchUrl: patchUrl,
            patchBytes: patchBytes,
            deviceAbi: deviceAbi,
            releaseNotes: releaseNotes,
          ),
        );
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
              body: Center(child: CircularProgressIndicator()));
        }
        final user = snapshot.data;
        if (user == null) {
          _cachedUid = null;
          _userDocStream = null;
          _cachedOrgId = null;
          _orgDocStream = null;
          return const LoginScreen();
        }
        return StreamBuilder<DocumentSnapshot>(
          stream: _getUserStream(user.uid),
          builder: (context, userDoc) {
            if (userDoc.connectionState == ConnectionState.waiting &&
                !userDoc.hasData) {
              return const Scaffold(
                  body: Center(child: CircularProgressIndicator()));
            }
            if (!userDoc.hasData || !userDoc.data!.exists) {
              return const LoginScreen();
            }
            final data = userDoc.data!.data() as ExpenseRecord;
            final role = (data['role'] ?? 'employee').toString();

            if (role == 'super_admin') {
              return SuperAdminHomeScreen(superAdminData: data);
            }

            final userOrgId = (data['orgId'] ?? defaultOrgId).toString().trim();
            final effectiveOrgId =
                userOrgId.isEmpty ? defaultOrgId : userOrgId;

            return StreamBuilder<DocumentSnapshot>(
              stream: _getOrgStream(effectiveOrgId),
              builder: (context, orgSnap) {
                Map<String, dynamic> orgData = defaultRpamOrgData();
                if (orgSnap.hasData &&
                    orgSnap.data!.exists &&
                    orgSnap.data!.data() != null) {
                  orgData = orgSnap.data!.data() as ExpenseRecord;
                }
                OrganizationSession.set(effectiveOrgId, orgData);
                final sub = SubscriptionStatus.fromOrgData(orgData);

                if (sub.isExpired) {
                  return SubscriptionExpiredScreen(
                    orgName: OrganizationSession.orgName,
                    status: sub,
                  );
                }

                Widget homeWidget;
                if (role == 'admin') {
                  homeWidget = AdminHomeScreen(
                    adminData: data,
                    orgId: effectiveOrgId,
                    orgData: orgData,
                  );
                } else if (role == 'accountant') {
                  homeWidget = AccountantHomeScreen(
                    userData: data,
                    orgId: effectiveOrgId,
                    orgData: orgData,
                  );
                } else {
                  homeWidget = EmployeeHomeScreen(
                    userData: data,
                    orgId: effectiveOrgId,
                    orgData: orgData,
                  );
                }

                if (sub.showCountdownWarning) {
                  return Column(
                    children: [
                      Material(
                        color: Colors.orange.shade800,
                        child: SafeArea(
                          bottom: false,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            child: Row(
                              children: [
                                const Icon(Icons.timer_outlined,
                                    color: Colors.white, size: 16),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    sub.countdownHeadline,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Expanded(child: homeWidget),
                    ],
                  );
                }
                return homeWidget;
              },
            );
          },
        );
      },
    );
  }
}

class SubscriptionExpiredScreen extends StatelessWidget {
  final String orgName;
  final SubscriptionStatus status;
  const SubscriptionExpiredScreen({
    super.key,
    required this.orgName,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    final expStr = status.expiresAt != null
        ? DateFormat('dd MMM yyyy, hh:mm a').format(status.expiresAt!)
        : 'Expired';
    return Scaffold(
      body: BamsMedicalBackground(
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Card(
                  elevation: 8,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22)),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircleAvatar(
                          radius: 34,
                          backgroundColor: Color(0xFFFFEBEE),
                          child: Icon(Icons.lock_clock_rounded,
                              color: Colors.red, size: 38),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'Subscription Expired',
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.bold,
                            color: Colors.red,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          orgName,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '${status.countdownHeadline}\n\nExpired on: $expStr\n\nPlease contact Super Admin to renew your Yearly Package.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 13, color: Colors.black87),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          height: 46,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                                backgroundColor: Colors.red),
                            onPressed: () => FirebaseAuth.instance.signOut(),
                            icon: const Icon(Icons.logout),
                            label: const Text('Back to Login'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ==================== 3D ANIMATED LOGO MEDALLION ====================
class Logo3DMedallion extends StatefulWidget {
  final double size;
  final String logoUrl;
  const Logo3DMedallion({
    super.key,
    this.size = 124,
    this.logoUrl = '',
  });

  @override
  State<Logo3DMedallion> createState() => _Logo3DMedallionState();
}

class _Logo3DMedallionState extends State<Logo3DMedallion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final angle = _ctrl.value * 2 * math.pi;
        final floatY = math.sin(angle) * 3.5;
        final rotY = math.sin(angle) * 0.11;
        final rotX = math.cos(angle) * 0.05;
        final shadowSpread = 2.0 + (1.0 - math.sin(angle)) * 1.5;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Transform.translate(
              offset: Offset(0, floatY),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0018)
                  ..rotateX(rotX)
                  ..rotateY(rotY),
                child: Container(
                  width: s,
                  height: s,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFFFFE082),
                        Color(0xFFD49B1A),
                        Color(0xFF1B5E20),
                      ],
                    ),
                    boxShadow: [
                      // 3D sculpted rim depth
                      const BoxShadow(
                        color: Color(0xFF0E3D13),
                        offset: Offset(0, 6),
                        blurRadius: 1,
                        spreadRadius: 0,
                      ),
                      // Soft ambient elevation shadow
                      BoxShadow(
                        color: const Color(0xFF1B5E20).withValues(alpha: 0.28),
                        offset: const Offset(0, 14),
                        blurRadius: 22,
                        spreadRadius: shadowSpread,
                      ),
                      // Warm golden rim glow
                      BoxShadow(
                        color: const Color(0xFFFFC107).withValues(alpha: 0.22),
                        offset: const Offset(0, -2),
                        blurRadius: 12,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(5),
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const RadialGradient(
                        center: Alignment(-0.25, -0.35),
                        radius: 0.95,
                        colors: [
                          Colors.white,
                          Color(0xFFFAFDF9),
                          Color(0xFFE8F1E8),
                        ],
                      ),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.9),
                        width: 1.5,
                      ),
                    ),
                    child: ClipOval(
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Padding(
                            padding: EdgeInsets.all(s * 0.08),
                            child: child!,
                          ),
                          // Glossy top-dome highlight for 3D glass finish
                          Positioned.fill(
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    stops: const [0.0, 0.42, 0.55, 1.0],
                                    colors: [
                                      Colors.white.withValues(alpha: 0.42),
                                      Colors.white.withValues(alpha: 0.08),
                                      Colors.transparent,
                                      Colors.black.withValues(alpha: 0.06),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            // Subtle elliptical ground reflection shadow
            Container(
              width: s * 0.62,
              height: 8,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.14),
                    blurRadius: 10,
                    spreadRadius: 1,
                  ),
                ],
              ),
            ),
          ],
        );
      },
      child: widget.logoUrl.trim().isNotEmpty
          ? Image.network(
              widget.logoUrl.trim(),
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) =>
                  Image.asset('assets/logo.png', fit: BoxFit.contain),
            )
          : Image.asset('assets/logo.png', fit: BoxFit.contain),
    );
  }
}

// ==================== ANIMATED BAMS MEDICAL & AYURVEDA BACKGROUND ====================
enum _BamsGraphicType {
  stethoscope,
  syringe,
  ayurvedaLeaf,
  mortarPestle,
  capsule,
  medicineBottle,
  medicalCross,
}

class _BamsFloatingItem {
  final _BamsGraphicType type;
  final double fx;
  final double fy;
  final double size;
  final double phase;
  final double driftX;
  final double driftY;
  final Color color;

  const _BamsFloatingItem({
    required this.type,
    required this.fx,
    required this.fy,
    required this.size,
    required this.phase,
    required this.driftX,
    required this.driftY,
    required this.color,
  });
}

class _BamsIconPainter extends CustomPainter {
  final _BamsGraphicType type;
  final Color color;
  const _BamsIconPainter({required this.type, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.065
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color.withValues(alpha: color.a * 0.45)
      ..style = PaintingStyle.fill;

    switch (type) {
      case _BamsGraphicType.stethoscope:
        // Earpieces & Y-tube
        final tube = Path()
          ..moveTo(w * 0.24, h * 0.14)
          ..quadraticBezierTo(w * 0.14, h * 0.48, w * 0.42, h * 0.52)
          ..quadraticBezierTo(w * 0.70, h * 0.48, w * 0.60, h * 0.14);
        canvas.drawPath(tube, stroke);
        // Ear tips
        canvas.drawCircle(Offset(w * 0.24, h * 0.13), w * 0.045, fill);
        canvas.drawCircle(Offset(w * 0.60, h * 0.13), w * 0.045, fill);
        // Stem curling to chest-piece
        final stem = Path()
          ..moveTo(w * 0.42, h * 0.52)
          ..cubicTo(w * 0.42, h * 0.88, w * 0.84, h * 0.88, w * 0.82, h * 0.60);
        canvas.drawPath(stem, stroke);
        // Chest diaphragm
        canvas.drawCircle(Offset(w * 0.82, h * 0.56), w * 0.11, fill);
        canvas.drawCircle(Offset(w * 0.82, h * 0.56), w * 0.11, stroke);
        break;

      case _BamsGraphicType.syringe:
        canvas.save();
        canvas.translate(w * 0.5, h * 0.5);
        canvas.rotate(-math.pi / 4);
        canvas.translate(-w * 0.5, -h * 0.5);
        // Plunger handle
        canvas.drawLine(Offset(w * 0.10, h * 0.40), Offset(w * 0.10, h * 0.60), stroke);
        canvas.drawLine(Offset(w * 0.10, h * 0.50), Offset(w * 0.28, h * 0.50), stroke);
        // Barrel
        final barrel = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.28, h * 0.36, w * 0.42, h * 0.28),
          Radius.circular(w * 0.04),
        );
        canvas.drawRRect(barrel, fill);
        canvas.drawRRect(barrel, stroke);
        // Graduation ticks
        for (final t in [0.38, 0.48, 0.58]) {
          canvas.drawLine(
            Offset(w * t, h * 0.36),
            Offset(w * t, h * 0.47),
            stroke..strokeWidth = w * 0.045,
          );
        }
        stroke.strokeWidth = w * 0.065;
        // Needle tip & drop
        canvas.drawLine(Offset(w * 0.70, h * 0.50), Offset(w * 0.92, h * 0.50), stroke);
        canvas.drawCircle(Offset(w * 0.94, h * 0.56), w * 0.04, fill);
        canvas.restore();
        break;

      case _BamsGraphicType.ayurvedaLeaf:
        // Twin Ayurvedic herbal leaves (Tulsi / Neem style)
        final leftLeaf = Path()
          ..moveTo(w * 0.48, h * 0.84)
          ..quadraticBezierTo(w * 0.08, h * 0.62, w * 0.20, h * 0.22)
          ..quadraticBezierTo(w * 0.50, h * 0.32, w * 0.48, h * 0.84);
        final rightLeaf = Path()
          ..moveTo(w * 0.52, h * 0.84)
          ..quadraticBezierTo(w * 0.92, h * 0.62, w * 0.80, h * 0.18)
          ..quadraticBezierTo(w * 0.48, h * 0.30, w * 0.52, h * 0.84);
        canvas.drawPath(leftLeaf, fill);
        canvas.drawPath(leftLeaf, stroke);
        canvas.drawPath(rightLeaf, fill);
        canvas.drawPath(rightLeaf, stroke);
        // Midribs
        canvas.drawLine(Offset(w * 0.48, h * 0.84), Offset(w * 0.26, h * 0.34), stroke);
        canvas.drawLine(Offset(w * 0.52, h * 0.84), Offset(w * 0.74, h * 0.30), stroke);
        break;

      case _BamsGraphicType.mortarPestle:
        // Pestle diagonal rod
        canvas.drawLine(Offset(w * 0.78, h * 0.16), Offset(w * 0.52, h * 0.52),
            stroke..strokeWidth = w * 0.09);
        stroke.strokeWidth = w * 0.065;
        // Mortar bowl
        final bowl = Path()
          ..moveTo(w * 0.16, h * 0.48)
          ..lineTo(w * 0.84, h * 0.48)
          ..quadraticBezierTo(w * 0.82, h * 0.82, w * 0.50, h * 0.84)
          ..quadraticBezierTo(w * 0.18, h * 0.82, w * 0.16, h * 0.48)
          ..close();
        canvas.drawPath(bowl, fill);
        canvas.drawPath(bowl, stroke);
        // Base foot
        canvas.drawLine(Offset(w * 0.34, h * 0.86), Offset(w * 0.66, h * 0.86), stroke);
        // Small herbal leaf poking out
        final leaf = Path()
          ..moveTo(w * 0.32, h * 0.46)
          ..quadraticBezierTo(w * 0.20, h * 0.26, w * 0.42, h * 0.24)
          ..quadraticBezierTo(w * 0.44, h * 0.38, w * 0.32, h * 0.46);
        canvas.drawPath(leaf, fill);
        canvas.drawPath(leaf, stroke);
        break;

      case _BamsGraphicType.capsule:
        canvas.save();
        canvas.translate(w * 0.5, h * 0.5);
        canvas.rotate(math.pi / 5);
        canvas.translate(-w * 0.5, -h * 0.5);
        final rect = Rect.fromLTWH(w * 0.14, h * 0.34, w * 0.72, h * 0.32);
        final halfRect = Rect.fromLTWH(w * 0.14, h * 0.34, w * 0.36, h * 0.32);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            halfRect,
            topLeft: Radius.circular(h * 0.16),
            bottomLeft: Radius.circular(h * 0.16),
          ),
          fill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(h * 0.16)),
          stroke,
        );
        canvas.drawLine(Offset(w * 0.50, h * 0.34), Offset(w * 0.50, h * 0.66), stroke);
        canvas.restore();
        break;

      case _BamsGraphicType.medicineBottle:
        // Cap & neck
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.36, h * 0.14, w * 0.28, h * 0.12),
            Radius.circular(w * 0.04),
          ),
          stroke,
        );
        // Bottle body
        final body = RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.24, h * 0.28, w * 0.52, h * 0.58),
          Radius.circular(w * 0.10),
        );
        canvas.drawRRect(body, fill);
        canvas.drawRRect(body, stroke);
        // Plus sign on bottle label
        canvas.drawLine(Offset(w * 0.50, h * 0.45), Offset(w * 0.50, h * 0.69), stroke);
        canvas.drawLine(Offset(w * 0.38, h * 0.57), Offset(w * 0.62, h * 0.57), stroke);
        break;

      case _BamsGraphicType.medicalCross:
        final cross = Path()
          ..moveTo(w * 0.38, h * 0.16)
          ..lineTo(w * 0.62, h * 0.16)
          ..lineTo(w * 0.62, h * 0.38)
          ..lineTo(w * 0.84, h * 0.38)
          ..lineTo(w * 0.84, h * 0.62)
          ..lineTo(w * 0.62, h * 0.62)
          ..lineTo(w * 0.62, h * 0.84)
          ..lineTo(w * 0.38, h * 0.84)
          ..lineTo(w * 0.38, h * 0.62)
          ..lineTo(w * 0.16, h * 0.62)
          ..lineTo(w * 0.16, h * 0.38)
          ..lineTo(w * 0.38, h * 0.38)
          ..close();
        canvas.drawPath(cross, fill);
        canvas.drawPath(cross, stroke);
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _BamsIconPainter oldDelegate) =>
      oldDelegate.type != type || oldDelegate.color != color;
}

class _EcgPulsePainter extends CustomPainter {
  final double progress;
  final Color color;
  const _EcgPulsePainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    final midY = size.height * 0.5;
    final cycleW = 130.0;
    final shift = progress * cycleW;

    path.moveTo(-cycleW + shift, midY);
    for (double x = -cycleW + shift; x < size.width + cycleW; x += cycleW) {
      path.lineTo(x + 36, midY);
      path.lineTo(x + 44, midY - 7);
      path.lineTo(x + 52, midY);
      path.lineTo(x + 60, midY + 9);
      path.lineTo(x + 68, midY - 24);
      path.lineTo(x + 76, midY + 14);
      path.lineTo(x + 84, midY);
      path.lineTo(x + 98, midY - 6);
      path.lineTo(x + 108, midY);
      path.lineTo(x + cycleW, midY);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _EcgPulsePainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class BamsMedicalBackground extends StatefulWidget {
  final Widget child;
  const BamsMedicalBackground({super.key, required this.child});

  @override
  State<BamsMedicalBackground> createState() => _BamsMedicalBackgroundState();
}

class _BamsMedicalBackgroundState extends State<BamsMedicalBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  static const List<_BamsFloatingItem> _items = [
    _BamsFloatingItem(
      type: _BamsGraphicType.stethoscope,
      fx: 0.08,
      fy: 0.09,
      size: 62,
      phase: 0.0,
      driftX: 8,
      driftY: 12,
      color: Color(0x451B5E20),
    ),
    _BamsFloatingItem(
      type: _BamsGraphicType.ayurvedaLeaf,
      fx: 0.84,
      fy: 0.08,
      size: 58,
      phase: 1.2,
      driftX: -10,
      driftY: 10,
      color: Color(0x482E7D32),
    ),
    _BamsFloatingItem(
      type: _BamsGraphicType.syringe,
      fx: 0.86,
      fy: 0.27,
      size: 52,
      phase: 2.3,
      driftX: 9,
      driftY: -10,
      color: Color(0x4200695C),
    ),
    _BamsFloatingItem(
      type: _BamsGraphicType.mortarPestle,
      fx: 0.05,
      fy: 0.31,
      size: 54,
      phase: 3.1,
      driftX: -7,
      driftY: 11,
      color: Color(0x45B27B12),
    ),
    _BamsFloatingItem(
      type: _BamsGraphicType.capsule,
      fx: 0.09,
      fy: 0.72,
      size: 48,
      phase: 0.8,
      driftX: 11,
      driftY: -9,
      color: Color(0x421565C0),
    ),
    _BamsFloatingItem(
      type: _BamsGraphicType.medicineBottle,
      fx: 0.85,
      fy: 0.70,
      size: 54,
      phase: 4.0,
      driftX: -8,
      driftY: 10,
      color: Color(0x451B5E20),
    ),
    _BamsFloatingItem(
      type: _BamsGraphicType.ayurvedaLeaf,
      fx: 0.14,
      fy: 0.90,
      size: 54,
      phase: 2.0,
      driftX: 9,
      driftY: -8,
      color: Color(0x482E7D32),
    ),
    _BamsFloatingItem(
      type: _BamsGraphicType.stethoscope,
      fx: 0.82,
      fy: 0.89,
      size: 58,
      phase: 5.1,
      driftX: -9,
      driftY: -11,
      color: Color(0x4200695C),
    ),
    _BamsFloatingItem(
      type: _BamsGraphicType.medicalCross,
      fx: 0.48,
      fy: 0.05,
      size: 40,
      phase: 1.7,
      driftX: 6,
      driftY: 8,
      color: Color(0x38D49B1A),
    ),
    _BamsFloatingItem(
      type: _BamsGraphicType.syringe,
      fx: 0.48,
      fy: 0.93,
      size: 46,
      phase: 3.6,
      driftX: -8,
      driftY: 7,
      color: Color(0x3E1B5E20),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        return Stack(
          children: [
            // Soft Ayurvedic emerald & warm sunlight gradient backdrop
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFFDCF2DF),
                      Color(0xFFF5FAF5),
                      Color(0xFFE7F3E8),
                      Color(0xFFFFF8E1),
                    ],
                    stops: [0.0, 0.38, 0.72, 1.0],
                  ),
                ),
              ),
            ),
            // Soft ambient glowing orbs
            Positioned(
              top: -60,
              left: -50,
              child: Container(
                width: 210,
                height: 210,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF43A047).withValues(alpha: 0.22),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: -70,
              right: -50,
              child: Container(
                width: 230,
                height: 230,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFFFFB300).withValues(alpha: 0.20),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            // Animated ECG heartbeat waves & floating medical/Ayurveda icons
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _ctrl,
                  builder: (context, _) {
                    final t = _ctrl.value;
                    final tau = t * 2 * math.pi;
                    return Stack(
                      children: [
                        Positioned(
                          top: h * 0.15,
                          left: 0,
                          right: 0,
                          height: 60,
                          child: CustomPaint(
                            painter: _EcgPulsePainter(
                              progress: t,
                              color: const Color(0xFF1B5E20)
                                  .withValues(alpha: 0.14),
                            ),
                          ),
                        ),
                        Positioned(
                          bottom: h * 0.08,
                          left: 0,
                          right: 0,
                          height: 60,
                          child: CustomPaint(
                            painter: _EcgPulsePainter(
                              progress: (t + 0.5) % 1.0,
                              color: const Color(0xFF00695C)
                                  .withValues(alpha: 0.13),
                            ),
                          ),
                        ),
                        ..._items.map((item) {
                          final dx =
                              math.sin(tau + item.phase) * item.driftX;
                          final dy =
                              math.cos(tau + item.phase) * item.driftY;
                          final rot =
                              math.sin(tau + item.phase * 1.3) * 0.16;
                          final scale =
                              0.94 + 0.08 * math.sin(tau + item.phase);
                          return Positioned(
                            left: (w * item.fx - item.size / 2) + dx,
                            top: (h * item.fy - item.size / 2) + dy,
                            child: Transform.rotate(
                              angle: rot,
                              child: Transform.scale(
                                scale: scale,
                                child: CustomPaint(
                                  size: Size(item.size, item.size),
                                  painter: _BamsIconPainter(
                                    type: item.type,
                                    color: item.color,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ],
                    );
                  },
                ),
              ),
            ),
            widget.child,
          ],
        );
      },
    );
  }
}

// ==================== LOGIN SCREEN ====================
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _loading = false;
  bool _obscure = true;
  bool _rememberMe = true;
  bool _hasSavedCredentials = false;
  String _selectedOrgId = defaultOrgId;
  String? _lastPopupShownKey;

  @override
  void initState() {
    super.initState();
    _loadSavedCredentials();
  }

  Future<void> _loadSavedCredentials() async {
    final saved = await SavedCredentialsHelper.load();
    final savedOrg = await SavedCredentialsHelper.loadSelectedOrgId();
    if (!mounted) return;
    setState(() {
      _selectedOrgId = savedOrg;
      _rememberMe = saved.remember;
      if (saved.email.isNotEmpty) {
        _emailCtrl.text = saved.email;
      }
      if (saved.password.isNotEmpty) {
        _passCtrl.text = saved.password;
      }
      _hasSavedCredentials =
          saved.email.isNotEmpty || saved.password.isNotEmpty;
    });
  }

  void _maybeShowSubscriptionPopup(
    String orgId,
    String orgName,
    SubscriptionStatus sub,
  ) {
    if (!sub.isExpired && !sub.showCountdownWarning) return;
    final key = '${orgId}_${sub.isExpired}_${sub.daysRemaining}';
    if (_lastPopupShownKey == key) return;
    _lastPopupShownKey = key;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              Icon(
                sub.isExpired
                    ? Icons.error_outline_rounded
                    : Icons.notifications_active_rounded,
                color: sub.isExpired ? Colors.red : Colors.orange.shade800,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  sub.isExpired
                      ? 'Subscription Expired'
                      : 'Subscription Renewal Alert',
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                orgName,
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              const SizedBox(height: 8),
              Text(
                sub.isExpired
                    ? 'Your subscription has expired. Please renew the app service (Yearly Package) to continue.'
                    : 'Your subscription expires in ${sub.daysRemaining} ${sub.daysRemaining == 1 ? 'day' : 'days'}.\n\nPlease renew the app service (Yearly Package) to avoid interruption.',
                style: const TextStyle(fontSize: 13.5),
              ),
            ],
          ),
          actions: [
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor:
                    sub.isExpired ? Colors.red : const Color(0xFF1B5E20),
              ),
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    });
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final email = _emailCtrl.text.trim();
    final password = _passCtrl.text.trim();
    if (email.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter both Email ID and Password.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    setState(() => _loading = true);
    try {
      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      unawaited(SavedCredentialsHelper.touchActivity());
      unawaited(SavedCredentialsHelper.saveSelectedOrgId(_selectedOrgId));
      unawaited(
        SavedCredentialsHelper.save(
          email: email,
          password: password,
          remember: _rememberMe,
        ),
      );
      if (cred.user != null) {
        unawaited(recordLoginAuditInBackground(cred.user!));
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:
                Text(e.message ?? 'Login failed. Please check credentials.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: BamsMedicalBackground(
          child: SafeArea(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('organizations')
                  .snapshots(),
              builder: (context, orgSnap) {
                final orgList = <Map<String, dynamic>>[];
                if (orgSnap.hasData) {
                  for (final doc in orgSnap.data!.docs) {
                    final d = doc.data() as ExpenseRecord;
                    orgList.add(<String, dynamic>{...d, 'orgId': doc.id});
                  }
                }
                if (orgList.isEmpty) {
                  orgList.add(defaultRpamOrgData());
                }
                orgList.sort((a, b) => (a['name'] ?? '')
                    .toString()
                    .compareTo((b['name'] ?? '').toString()));

                final selectedOrg = orgList.firstWhere(
                  (o) => o['orgId'] == _selectedOrgId,
                  orElse: () => orgList.first,
                );
                final effectiveOrgId = selectedOrg['orgId'].toString();
                final orgName = (selectedOrg['name'] ??
                        'Ramrao Patil Ayurved Mahavidyalaya & Rugnalaya')
                    .toString();
                final shortName =
                    (selectedOrg['shortName'] ?? 'RPAM MANAGER').toString();
                final logoUrl = (selectedOrg['logoUrl'] ?? '').toString();
                final sub = SubscriptionStatus.fromOrgData(selectedOrg);

                _maybeShowSubscriptionPopup(effectiveOrgId, orgName, sub);

                return Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 20),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Card(
                        elevation: 8,
                        color: Colors.white.withValues(alpha: 0.94),
                        surfaceTintColor: Colors.white,
                        shadowColor:
                            const Color(0xFF1B5E20).withValues(alpha: 0.18),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Logo3DMedallion(size: 112, logoUrl: logoUrl),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.center,
                                  child: Text(
                                    shortName.isNotEmpty
                                        ? shortName
                                        : 'RPAM MANAGER',
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    style: const TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF1B5E20),
                                      letterSpacing: 1.0,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Container(
                                width: 64,
                                height: 3.5,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(4),
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFFD49B1A),
                                      Color(0xFF1B5E20),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                orgName,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: Colors.black54,
                                  height: 1.35,
                                  fontWeight: FontWeight.w500,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              if (sub.isExpired || sub.showCountdownWarning) ...[
                                const SizedBox(height: 12),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: sub.isExpired
                                        ? Colors.red.shade50
                                        : Colors.orange.shade50,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: sub.isExpired
                                          ? Colors.red.shade300
                                          : Colors.orange.shade400,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        sub.isExpired
                                            ? Icons.error_outline_rounded
                                            : Icons.hourglass_bottom_rounded,
                                        color: sub.isExpired
                                            ? Colors.red.shade700
                                            : Colors.orange.shade900,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          sub.countdownHeadline,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: sub.isExpired
                                                ? Colors.red.shade900
                                                : Colors.orange.shade900,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              const SizedBox(height: 14),
                              DropdownButtonFormField<String>(
                                value: effectiveOrgId,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Select College / Organization',
                                  prefixIcon: Icon(Icons.school_outlined),
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: orgList
                                    .map((o) => DropdownMenuItem<String>(
                                          value: o['orgId'].toString(),
                                          child: Text(
                                            (o['name'] ?? '').toString(),
                                            overflow: TextOverflow.ellipsis,
                                            style:
                                                const TextStyle(fontSize: 13),
                                          ),
                                        ))
                                    .toList(),
                                onChanged: (v) {
                                  if (v == null) return;
                                  setState(() {
                                    _selectedOrgId = v;
                                    _lastPopupShownKey = null;
                                  });
                                  unawaited(
                                      SavedCredentialsHelper.saveSelectedOrgId(
                                          v));
                                },
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _emailCtrl,
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'User ID (Email)',
                                  prefixIcon: Icon(Icons.email_outlined),
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _passCtrl,
                                obscureText: _obscure,
                                onSubmitted: (_) => _loading ? null : _login(),
                                decoration: InputDecoration(
                                  labelText: 'Password',
                                  prefixIcon: const Icon(Icons.lock_outline),
                                  suffixIcon: IconButton(
                                    icon: Icon(_obscure
                                        ? Icons.visibility
                                        : Icons.visibility_off),
                                    onPressed: () =>
                                        setState(() => _obscure = !_obscure),
                                  ),
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  SizedBox(
                                    width: 28,
                                    height: 28,
                                    child: Checkbox(
                                      value: _rememberMe,
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      onChanged: (v) => setState(
                                          () => _rememberMe = v ?? true),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: GestureDetector(
                                      onTap: () => setState(
                                          () => _rememberMe = !_rememberMe),
                                      child: const Text(
                                        'Remember User ID & Password',
                                        style: TextStyle(fontSize: 13),
                                      ),
                                    ),
                                  ),
                                  if (_hasSavedCredentials)
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8),
                                        minimumSize: const Size(0, 32),
                                      ),
                                      onPressed: () async {
                                        await SavedCredentialsHelper.clear();
                                        if (!mounted) return;
                                        setState(() {
                                          _emailCtrl.clear();
                                          _passCtrl.clear();
                                          _rememberMe = false;
                                          _hasSavedCredentials = false;
                                        });
                                      },
                                      child: const Text('Clear',
                                          style: TextStyle(fontSize: 12)),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              SizedBox(
                                width: double.infinity,
                                height: 48,
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF1B5E20),
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: _loading ? null : _login,
                                  icon: _loading
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Icon(Icons.login),
                                  label:
                                      Text(_loading ? 'Signing In...' : 'Login'),
                                ),
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'Build v1.0.$currentAppBuild | Auto-logout after 5 min idle',
                                style: TextStyle(
                                    fontSize: 11, color: Colors.black45),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

// ==================== IMAGE COMPRESS + CLOUDINARY HELPER ====================
Future<String?> compressAndUploadImage(File rawFile,
    {String prefix = 'rpam_receipt', int maxDim = 1024}) async {
  final dir = await getTemporaryDirectory();
  final targetPath =
      '${dir.path}/${prefix}_${DateTime.now().millisecondsSinceEpoch}.jpg';

  final compressed = await FlutterImageCompress.compressAndGetFile(
    rawFile.absolute.path,
    targetPath,
    quality: 70,
    minWidth: maxDim,
    minHeight: maxDim,
  );
  if (compressed == null) return null;

  final uri = Uri.parse(
      'https://api.cloudinary.com/v1_1/$cloudinaryCloudName/image/upload');
  final request = http.MultipartRequest('POST', uri)
    ..fields['upload_preset'] = cloudinaryUploadPreset
    ..files.add(await http.MultipartFile.fromPath('file', compressed.path));

  final response = await request.send();
  if (response.statusCode == 200) {
    final resStr = await response.stream.bytesToString();
    final jsonMap = json.decode(resStr) as ExpenseRecord;
    return jsonMap['secure_url']?.toString();
  }
  return null;
}

// ==================== REUSABLE EXPENSE SUBMISSION & HISTORY WIDGET ====================
class PersonalExpenseSection extends StatefulWidget {
  final ExpenseRecord userData;
  final String dashboardHeading;
  const PersonalExpenseSection({
    super.key,
    required this.userData,
    this.dashboardHeading = 'My Expense Dashboard',
  });

  @override
  State<PersonalExpenseSection> createState() => _PersonalExpenseSectionState();
}

class _PersonalExpenseSectionState extends State<PersonalExpenseSection>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final _titleCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _billNoCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  String _selectedCategory = expenseCategories.first;
  String _historySearch = '';
  String _historyStatusFilter = 'All';
  File? _receiptImage;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _titleCtrl.dispose();
    _amountCtrl.dispose();
    _billNoCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickReceipt(ImageSource source) async {
    final picked = await ImagePicker().pickImage(source: source);
    if (picked != null) {
      setState(() => _receiptImage = File(picked.path));
    }
  }

  Future<void> _submitExpense() async {
    final title = _titleCtrl.text.trim();
    final parsedAmt = double.tryParse(_amountCtrl.text.trim());
    if (title.isEmpty || _amountCtrl.text.trim().isEmpty || _receiptImage == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Title, Amount, and Receipt Photo are required.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    if (parsedAmt == null || parsedAmt <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid amount greater than 0.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    setState(() => _submitting = true);
    try {
      final url = await compressAndUploadImage(_receiptImage!);
      if (url == null) throw Exception('Receipt upload failed');

      await FirebaseFirestore.instance.collection('expenses').add({
        'orgId': OrganizationSession.currentOrgId,
        'userId': widget.userData['uid'],
        'userName': widget.userData['name'],
        'department': widget.userData['department'],
        'category': _selectedCategory,
        'billNo': _billNoCtrl.text.trim(),
        'title': title,
        'description': _descCtrl.text.trim(),
        'amount': parsedAmt,
        'paidAmount': 0.0,
        'paymentMode': '',
        'rejectionReason': '',
        'receiptUrl': url,
        'status': 'pending_admin',
        'createdAt': FieldValue.serverTimestamp(),
      });

      _titleCtrl.clear();
      _amountCtrl.clear();
      _billNoCtrl.clear();
      _descCtrl.clear();
      setState(() => _receiptImage = null);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Expense submitted to Admin successfully.'),
            backgroundColor: Colors.green,
          ),
        );
        _tabCtrl.animateTo(2);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _openPersonalStatementPreview(
    List<ExpenseRecord> records, {
    ReportFormat initialFormat = ReportFormat.pdf,
  }) {
    final userName = (widget.userData['name'] ?? 'Employee').toString();
    final dept = (widget.userData['department'] ?? 'General').toString();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReportPreviewScreen(
          title: 'Personal Expense Statement - $userName ($dept)',
          period: 'All Time',
          department: dept,
          category: 'All',
          data: records,
          initialFormat: initialFormat,
        ),
      ),
    );
  }

  Future<void> _directPrintStatement(List<ExpenseRecord> records) async {
    final userName = (widget.userData['name'] ?? 'Employee').toString();
    final dept = (widget.userData['department'] ?? 'General').toString();
    try {
      final bytes = await ReportExportService.buildPdfBytes(
        title: 'Personal Expense Statement - $userName ($dept)',
        period: 'All Time',
        department: dept,
        category: 'All',
        data: records,
      );
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'RPAM_Statement_${_sanitizeFilePart(userName)}.pdf',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Print error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Widget _buildQuickActionTile({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: color, size: 20),
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final deptName = (widget.userData['department'] ?? '').toString();
    final userName = (widget.userData['name'] ?? '').toString();
    final userEmail = (widget.userData['email'] ?? '').toString();
    final photoUrl = (widget.userData['photoUrl'] ?? '').toString();
    final deptColor = getDepartmentColor(deptName);

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('expenses')
          .where('userId', isEqualTo: widget.userData['uid'])
          .snapshots(),
      builder: (context, snap) {
        final rawDocs = List<QueryDocumentSnapshot>.from(
          snap.data?.docs ?? <QueryDocumentSnapshot>[],
        ).where((doc) {
          final d = doc.data() as ExpenseRecord;
          return docMatchesOrg(d, OrganizationSession.currentOrgId);
        }).toList();
        rawDocs.sort((a, b) {
          final aTs = (a.data() as ExpenseRecord)['createdAt'] as Timestamp?;
          final bTs = (b.data() as ExpenseRecord)['createdAt'] as Timestamp?;
          if (aTs == null && bTs == null) return 0;
          if (aTs == null) return -1;
          if (bTs == null) return 1;
          return bTs.compareTo(aTs);
        });

        final allRecords =
            rawDocs.map((e) => e.data() as ExpenseRecord).toList();

        double totalClaimed = 0;
        double totalPaid = 0;
        double totalPending = 0;
        int pendingCount = 0;
        int rejectedCount = 0;
        final Map<String, double> myCatTotals = {};

        for (final d in allRecords) {
          final status = (d['status'] ?? '').toString();
          final amt = ((d['amount'] ?? 0) as num).toDouble();
          final paid = ((d['paidAmount'] ?? 0) as num).toDouble();
          final cat = (d['category'] ?? 'General').toString();
          final isRejected =
              status == 'rejected' || status == 'rejected_accountant';

          if (isRejected) {
            rejectedCount++;
          } else {
            totalClaimed += amt;
            myCatTotals[cat] = (myCatTotals[cat] ?? 0) + amt;
          }
          totalPaid += paid;
          if (status == 'pending_admin' || status == 'approved_admin') {
            pendingCount++;
            totalPending += amt;
          }
        }

        final sortedCatTotals = Map<String, double>.fromEntries(
          myCatTotals.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value)),
        );

        final filteredHistory = rawDocs.where((doc) {
          final d = doc.data() as ExpenseRecord;
          final status = (d['status'] ?? '').toString();
          if (_historyStatusFilter == 'rejected_any') {
            if (status != 'rejected' && status != 'rejected_accountant') {
              return false;
            }
          } else if (_historyStatusFilter != 'All' &&
              status != _historyStatusFilter) {
            return false;
          }
          if (_historySearch.trim().isNotEmpty) {
            final q = _historySearch.toLowerCase();
            final hay =
                '${d['title']} ${d['category']} ${d['billNo']} ${d['description']}'
                    .toLowerCase();
            if (!hay.contains(q)) return false;
          }
          return true;
        }).toList();

        return Column(
          children: [
            Material(
              color: Colors.white,
              elevation: 0.5,
              child: TabBar(
                controller: _tabCtrl,
                labelColor: const Color(0xFF1B5E20),
                unselectedLabelColor: Colors.black54,
                indicatorColor: const Color(0xFF1B5E20),
                labelStyle: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
                tabs: [
                  const Tab(
                    icon: Icon(Icons.dashboard_outlined, size: 18),
                    text: 'Overview',
                  ),
                  const Tab(
                    icon: Icon(Icons.add_circle_outline, size: 18),
                    text: 'New Expense',
                  ),
                  Tab(
                    icon: const Icon(Icons.history_rounded, size: 18),
                    text: 'History (${rawDocs.length})',
                  ),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabCtrl,
                children: [
                  // ===== TAB 0: PERSONAL OVERVIEW =====
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Card(
                          color: deptColor.withValues(alpha: 0.08),
                          elevation: 0,
                          child: ListTile(
                            leading: buildUserAvatar(
                              photoUrl: photoUrl,
                              fallbackName: userName,
                              bgColor: deptColor,
                              radius: 24,
                            ),
                            title: Text(
                              userName,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(getDepartmentIcon(deptName),
                                        size: 14, color: deptColor),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        'Department: $deptName',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                if (userEmail.isNotEmpty)
                                  Text(
                                    userEmail,
                                    style: const TextStyle(
                                        fontSize: 11.5, color: Colors.black54),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          widget.dashboardHeading,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: GradientStatCard(
                                title: 'Total Claimed',
                                value: 'Rs.${totalClaimed.toStringAsFixed(0)}',
                                icon: Icons.account_balance_wallet,
                                colors: const [
                                  Color(0xFF1565C0),
                                  Color(0xFF42A5F5)
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: GradientStatCard(
                                title: 'Total Paid',
                                value: 'Rs.${totalPaid.toStringAsFixed(0)}',
                                icon: Icons.check_circle,
                                colors: const [
                                  Color(0xFF2E7D32),
                                  Color(0xFF66BB6A)
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: GradientStatCard(
                                title: 'Pending ($pendingCount)',
                                value: 'Rs.${totalPending.toStringAsFixed(0)}',
                                icon: Icons.hourglass_bottom,
                                colors: const [
                                  Color(0xFFEF6C00),
                                  Color(0xFFFFA726)
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: GradientStatCard(
                                title: 'Rejected Bills',
                                value: '$rejectedCount',
                                icon: Icons.cancel_outlined,
                                colors: const [
                                  Color(0xFFC62828),
                                  Color(0xFFEF5350)
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'One-Touch Quick Access',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            _buildQuickActionTile(
                              label: 'Submit Expense',
                              icon: Icons.add_card_rounded,
                              color: const Color(0xFF1B5E20),
                              onTap: () => _tabCtrl.animateTo(1),
                            ),
                            const SizedBox(width: 8),
                            _buildQuickActionTile(
                              label: 'My History',
                              icon: Icons.receipt_long_rounded,
                              color: const Color(0xFF1565C0),
                              onTap: () => _tabCtrl.animateTo(2),
                            ),
                            const SizedBox(width: 8),
                            _buildQuickActionTile(
                              label: 'Statement',
                              icon: Icons.print_rounded,
                              color: const Color(0xFF6A1B9A),
                              onTap: allRecords.isEmpty
                                  ? () {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                              'No expenses yet to generate a statement.'),
                                        ),
                                      );
                                    }
                                  : () => _openPersonalStatementPreview(
                                      allRecords),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        GraphicalBreakdownCard(
                          heading: 'My Expense Status Summary',
                          customTotal: totalClaimed,
                          values: {
                            'Total Claimed': totalClaimed,
                            'Paid Received': totalPaid,
                            'Pending Amount': totalPending,
                          },
                          palette: const [
                            Color(0xFF1565C0),
                            Color(0xFF2E7D32),
                            Color(0xFFEF6C00),
                          ],
                        ),
                        if (sortedCatTotals.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          GraphicalBreakdownCard(
                            heading: 'My Category-Wise Spend',
                            values: sortedCatTotals,
                            palette: const [
                              Color(0xFF00897B),
                              Color(0xFF3949AB),
                              Color(0xFFD81B60),
                              Color(0xFFF4511E),
                              Color(0xFF43A047),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),

                  // ===== TAB 1: SUBMIT NEW EXPENSE =====
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(14),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.add_card_rounded,
                                    color: Color(0xFF1B5E20)),
                                SizedBox(width: 8),
                                Text(
                                  'Submit New Expense Claim',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            StreamBuilder<QuerySnapshot>(
                              stream: FirebaseFirestore.instance
                                  .collection('categories')
                                  .orderBy('name')
                                  .snapshots(),
                              builder: (context, catSnap) {
                                final cats = mergeCategories(catSnap.data);
                                final currentVal =
                                    cats.contains(_selectedCategory)
                                        ? _selectedCategory
                                        : cats.first;
                                return DropdownButtonFormField<String>(
                                  value: currentVal,
                                  decoration: const InputDecoration(
                                    labelText: 'Expense Category',
                                    prefixIcon: Icon(Icons.category_outlined),
                                    border: OutlineInputBorder(),
                                  ),
                                  items: cats
                                      .map((c) => DropdownMenuItem<String>(
                                          value: c, child: Text(c)))
                                      .toList(),
                                  onChanged: (v) => setState(() =>
                                      _selectedCategory = v ?? cats.first),
                                );
                              },
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _titleCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Expense Title (e.g., Lab Chemicals)',
                                prefixIcon: Icon(Icons.title),
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _amountCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    decoration: const InputDecoration(
                                      labelText: 'Amount (Rs)',
                                      prefixIcon: Icon(Icons.currency_rupee),
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextField(
                                    controller: _billNoCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Bill / Voucher No.',
                                      prefixIcon: Icon(Icons.tag),
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _descCtrl,
                              maxLines: 2,
                              decoration: const InputDecoration(
                                labelText: 'Details / Note (Optional)',
                                prefixIcon: Icon(Icons.notes),
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Attach Receipt Photo (Required)',
                              style: TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 13),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                FilledButton.tonalIcon(
                                  onPressed: () =>
                                      _pickReceipt(ImageSource.camera),
                                  icon: const Icon(Icons.camera_alt),
                                  label: const Text('Camera'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      _pickReceipt(ImageSource.gallery),
                                  icon: const Icon(Icons.photo_library),
                                  label: const Text('Gallery'),
                                ),
                                if (_receiptImage != null)
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                        foregroundColor: Colors.red),
                                    onPressed: () =>
                                        setState(() => _receiptImage = null),
                                    icon: const Icon(Icons.close, size: 16),
                                    label: const Text('Remove'),
                                  ),
                              ],
                            ),
                            if (_receiptImage != null) ...[
                              const SizedBox(height: 10),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.file(
                                  _receiptImage!,
                                  height: 160,
                                  width: double.infinity,
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ],
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              height: 48,
                              child: FilledButton.icon(
                                onPressed: _submitting ? null : _submitExpense,
                                icon: _submitting
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(Icons.send_rounded),
                                label: Text(_submitting
                                    ? 'Submitting...'
                                    : 'Submit Expense'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // ===== TAB 2: EXPENSE HISTORY & STATEMENT EXPORT =====
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextField(
                                decoration: const InputDecoration(
                                  hintText: 'Search title, category, bill...',
                                  prefixIcon: Icon(Icons.search),
                                  isDense: true,
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(),
                                ),
                                onChanged: (v) =>
                                    setState(() => _historySearch = v),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: DropdownButtonFormField<String>(
                                value: _historyStatusFilter,
                                isDense: true,
                                decoration: const InputDecoration(
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(),
                                ),
                                items: const [
                                  DropdownMenuItem(
                                      value: 'All', child: Text('All')),
                                  DropdownMenuItem(
                                      value: 'pending_admin',
                                      child: Text('Pending')),
                                  DropdownMenuItem(
                                      value: 'approved_admin',
                                      child: Text('Approved')),
                                  DropdownMenuItem(
                                      value: 'paid', child: Text('Paid')),
                                  DropdownMenuItem(
                                      value: 'rejected_any',
                                      child: Text('Rejected')),
                                ],
                                onChanged: (v) => setState(
                                    () => _historyStatusFilter = v ?? 'All'),
                              ),
                            ),
                          ],
                        ),
                        if (allRecords.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Card(
                            color: const Color(0xFFE8F5E9),
                            elevation: 0,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              child: Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'My Expense Statement',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13),
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: () =>
                                        _openPersonalStatementPreview(
                                      filteredHistory
                                          .map((e) => e.data() as ExpenseRecord)
                                          .toList(),
                                    ),
                                    icon: const Icon(Icons.preview, size: 17),
                                    label: const Text('Preview'),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.print,
                                        color: Color(0xFF1B5E20)),
                                    tooltip: 'Print Statement',
                                    onPressed: () => _directPrintStatement(
                                      filteredHistory
                                          .map((e) => e.data() as ExpenseRecord)
                                          .toList(),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Expanded(
                          child: !snap.hasData
                              ? const Center(child: CircularProgressIndicator())
                              : filteredHistory.isEmpty
                                  ? const Center(
                                      child: Text(
                                          'No expense records match the selected filter.'),
                                    )
                                  : ListView.builder(
                                      itemCount: filteredHistory.length,
                                      itemBuilder: (context, i) {
                                        final d = filteredHistory[i].data()
                                            as ExpenseRecord;
                                        final ts = d['createdAt'] as Timestamp?;
                                        final reason =
                                            (d['rejectionReason'] ?? '')
                                                .toString();
                                        final billNo =
                                            (d['billNo'] ?? '').toString();
                                        final paymentMode =
                                            (d['paymentMode'] ?? '').toString();
                                        final cat =
                                            (d['category'] ?? '').toString();
                                        final receiptUrl =
                                            (d['receiptUrl'] ?? '')
                                                .toString()
                                                .trim();
                                        return Card(
                                          margin: const EdgeInsets.symmetric(
                                              vertical: 4),
                                          child: Padding(
                                            padding: const EdgeInsets.all(11),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    CircleAvatar(
                                                      radius: 16,
                                                      backgroundColor:
                                                          const Color(
                                                              0xFF1B5E20),
                                                      child: Icon(
                                                        getCategoryIcon(cat),
                                                        color: Colors.white,
                                                        size: 16,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Expanded(
                                                      child: Text(
                                                        '${d['title']} - Rs.${d['amount']}',
                                                        style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 15,
                                                        ),
                                                      ),
                                                    ),
                                                    if (receiptUrl.isNotEmpty)
                                                      IconButton(
                                                        icon: const Icon(
                                                          Icons.receipt_long,
                                                          color: Colors.green,
                                                        ),
                                                        tooltip: 'View Receipt',
                                                        onPressed: () =>
                                                            showReceiptDialog(
                                                          context,
                                                          receiptUrl,
                                                          (d['title'] ?? '')
                                                              .toString(),
                                                        ),
                                                      )
                                                    else
                                                      const Tooltip(
                                                        message:
                                                            'Receipt deleted by Admin',
                                                        child: Padding(
                                                          padding:
                                                              EdgeInsets.all(8),
                                                          child: Icon(
                                                            Icons
                                                                .no_photography_outlined,
                                                            color: Colors.grey,
                                                            size: 20,
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                                Text(
                                                  '$cat${billNo.isNotEmpty ? ' • Bill #$billNo' : ''} • ${formatDateTime(ts)}',
                                                  style: const TextStyle(
                                                      fontSize: 12,
                                                      color: Colors.black54),
                                                ),
                                                const SizedBox(height: 6),
                                                Wrap(
                                                  spacing: 8,
                                                  runSpacing: 4,
                                                  crossAxisAlignment:
                                                      WrapCrossAlignment.center,
                                                  children: [
                                                    buildStatusBadge(
                                                        (d['status'] ?? '')
                                                            .toString()),
                                                    Text(
                                                      'Paid: Rs.${d['paidAmount']}${paymentMode.isNotEmpty ? ' ($paymentMode)' : ''}',
                                                      style: const TextStyle(
                                                          fontSize: 12),
                                                    ),
                                                  ],
                                                ),
                                                if (reason.isNotEmpty) ...[
                                                  const SizedBox(height: 6),
                                                  Container(
                                                    width: double.infinity,
                                                    padding:
                                                        const EdgeInsets.all(8),
                                                    decoration: BoxDecoration(
                                                      color: Colors.red.shade50,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8),
                                                    ),
                                                    child: Text(
                                                      'Rejection Reason: $reason',
                                                      style: const TextStyle(
                                                        color: Colors.red,
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

// ==================== EMPLOYEE SCREEN ====================
class EmployeeHomeScreen extends StatelessWidget {
  final ExpenseRecord userData;
  final String? orgId;
  final Map<String, dynamic>? orgData;
  const EmployeeHomeScreen({
    super.key,
    required this.userData,
    this.orgId,
    this.orgData,
  });

  @override
  Widget build(BuildContext context) {
    final photoUrl = (userData['photoUrl'] ?? '').toString();
    final userName = (userData['name'] ?? 'Employee').toString();
    final dept = (userData['department'] ?? '').toString();
    final orgShort = (orgData?['shortName'] ?? OrganizationSession.shortName)
        .toString();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0.5,
        titleSpacing: 12,
        title: Row(
          children: [
            buildUserAvatar(
              photoUrl: photoUrl,
              fallbackName: userName,
              bgColor: getDepartmentColor(dept),
              radius: 17,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    userName,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    '$orgShort • $dept',
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(fontSize: 11, color: Colors.black54),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: () => FirebaseAuth.instance.signOut(),
          ),
        ],
      ),
      body: PersonalExpenseSection(userData: userData),
    );
  }
}

IconData getCategoryIcon(String category) {
  final c = category.toLowerCase();
  if (c.contains('lab') || c.contains('chemical')) return Icons.science_rounded;
  if (c.contains('herb') || c.contains('pharmacy')) {
    return Icons.local_pharmacy_rounded;
  }
  if (c.contains('hospital') || c.contains('opd')) {
    return Icons.local_hospital_rounded;
  }
  if (c.contains('stationery') || c.contains('print')) {
    return Icons.print_rounded;
  }
  if (c.contains('equipment') || c.contains('maint')) {
    return Icons.build_rounded;
  }
  if (c.contains('seminar') || c.contains('event')) return Icons.event_rounded;
  if (c.contains('travel') || c.contains('ta/da')) {
    return Icons.directions_car_rounded;
  }
  if (c.contains('office') || c.contains('utility')) {
    return Icons.electric_bolt_rounded;
  }
  return Icons.category_rounded;
}

List<String> mergeCategories(
  QuerySnapshot? customCatSnap, {
  String? orgId,
}) {
  final effectiveOrg = orgId ?? OrganizationSession.currentOrgId;
  final seen = <String>{};
  final result = <String>[];
  for (final c in expenseCategories) {
    if (seen.add(c.toLowerCase())) result.add(c);
  }
  if (customCatSnap != null) {
    for (final doc in customCatSnap.docs) {
      final data = doc.data() as ExpenseRecord;
      if (!docMatchesOrg(data, effectiveOrg)) continue;
      final name = (data['name'] ?? '').toString().trim();
      if (name.isNotEmpty && seen.add(name.toLowerCase())) {
        result.add(name);
      }
    }
  }
  return result;
}

// ==================== ADMIN SCREEN (5 TABS, ORG-SCOPED) ====================
class AdminHomeScreen extends StatefulWidget {
  final ExpenseRecord adminData;
  final String? orgId;
  final Map<String, dynamic>? orgData;
  final bool isSuperAdminMode;
  const AdminHomeScreen({
    super.key,
    required this.adminData,
    this.orgId,
    this.orgData,
    this.isSuperAdminMode = false,
  });

  @override
  State<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends State<AdminHomeScreen> {
  int _tabIndex = 0;
  bool _canBootstrapSuperAdmin = false;

  @override
  void initState() {
    super.initState();
    if (widget.orgId != null && widget.orgData != null) {
      OrganizationSession.set(widget.orgId!, widget.orgData!);
    }
    unawaited(AppBackupService.runAutoDailyBackupIfDue());
    if (!widget.isSuperAdminMode) {
      unawaited(_checkSuperAdminBootstrap());
    }
  }

  Future<void> _checkSuperAdminBootstrap() async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .where('role', isEqualTo: 'super_admin')
          .limit(1)
          .get();
      if (snap.docs.isEmpty && mounted) {
        setState(() => _canBootstrapSuperAdmin = true);
      }
    } catch (_) {}
  }

  Future<void> _promoteToSuperAdmin() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.verified_user, color: Color(0xFF1B5E20)),
            SizedBox(width: 8),
            Expanded(child: Text('Enable Super Admin Mode')),
          ],
        ),
        content: const Text(
          'Promote this owner account to Super Admin?\n\nAs Super Admin, you can register multiple colleges, set 1-day trials & yearly packages, create each college\'s first Admin, and manage all organizations.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Enable Super Admin'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    await FirebaseFirestore.instance.collection('users').doc(uid).update({
      'role': 'super_admin',
    });
  }

  void _navigateToTab(int index) {
    if (index >= 0 && index < 5) {
      setState(() => _tabIndex = index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final adminName = (widget.adminData['name'] ?? 'Admin').toString();
    final photoUrl = (widget.adminData['photoUrl'] ?? '').toString();
    final orgName =
        (widget.orgData?['name'] ?? OrganizationSession.orgName).toString();
    final pages = [
      AdminApprovalsAndDashboardTab(onNavigateToTab: _navigateToTab),
      const AdminDepartmentWiseViewTab(isAdmin: true),
      const AdminDepartmentsTab(),
      const AdminUsersTab(),
      const AdminReportsTab(isAdmin: true),
    ];

    const tabTitles = [
      'Admin Dashboard',
      'Department Requests',
      'Manage Departments',
      'Manage Users',
      'Reports & Print',
    ];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0.5,
        leading: widget.isSuperAdminMode
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Back to Super Admin',
                onPressed: () => Navigator.pop(context),
              )
            : null,
        titleSpacing: widget.isSuperAdminMode ? 0 : 12,
        title: Row(
          children: [
            buildUserAvatar(
              photoUrl: photoUrl,
              fallbackName: adminName,
              bgColor: const Color(0xFF1B5E20),
              radius: 17,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tabTitles[_tabIndex],
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '$orgName • $adminName',
                    style: const TextStyle(fontSize: 11, color: Colors.black54),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (_canBootstrapSuperAdmin && !widget.isSuperAdminMode)
            IconButton(
              icon: const Icon(Icons.admin_panel_settings_rounded,
                  color: Colors.deepPurple),
              tooltip: 'Enable Super Admin Mode',
              onPressed: _promoteToSuperAdmin,
            ),
          IconButton(
            icon: const Icon(Icons.upload_file_rounded,
                color: Color(0xFF1B5E20)),
            tooltip: 'Bulk Excel Import / Export',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const BulkExcelScreen()),
            ),
          ),
          if (_tabIndex != 0)
            IconButton(
              icon: const Icon(Icons.dashboard_outlined),
              tooltip: 'Back to Dashboard',
              onPressed: () => _navigateToTab(0),
            ),
          if (!widget.isSuperAdminMode)
            IconButton(
              icon: const Icon(Icons.logout),
              tooltip: 'Logout',
              onPressed: () => FirebaseAuth.instance.signOut(),
            ),
        ],
      ),
      body: pages[_tabIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        backgroundColor: Colors.white,
        onDestinationSelected: _navigateToTab,
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard),
              label: 'Dashboard'),
          NavigationDestination(
              icon: Icon(Icons.folder_shared_outlined),
              selectedIcon: Icon(Icons.folder_shared),
              label: 'Dept View'),
          NavigationDestination(
              icon: Icon(Icons.apartment_outlined),
              selectedIcon: Icon(Icons.apartment),
              label: 'Depts'),
          NavigationDestination(
              icon: Icon(Icons.people_outline),
              selectedIcon: Icon(Icons.people),
              label: 'Users'),
          NavigationDestination(
              icon: Icon(Icons.analytics_outlined),
              selectedIcon: Icon(Icons.analytics),
              label: 'Reports'),
        ],
      ),
    );
  }
}

// ---------- TAB 1: NEAT & CLEAN ADMIN DASHBOARD WITH SEPARATE TABS & ONE-TOUCH ACCESS ----------
class AdminApprovalsAndDashboardTab extends StatefulWidget {
  final ValueChanged<int> onNavigateToTab;
  const AdminApprovalsAndDashboardTab({
    super.key,
    required this.onNavigateToTab,
  });

  @override
  State<AdminApprovalsAndDashboardTab> createState() =>
      _AdminApprovalsAndDashboardTabState();
}

class _AdminApprovalsAndDashboardTabState
    extends State<AdminApprovalsAndDashboardTab>
    with SingleTickerProviderStateMixin {
  late final TabController _dashTabCtrl;
  String _statusFilter = 'All';
  String _searchQuery = '';
  String _empSearchQuery = '';

  @override
  void initState() {
    super.initState();
    _dashTabCtrl = TabController(length: 8, vsync: this);
  }

  @override
  void dispose() {
    _dashTabCtrl.dispose();
    super.dispose();
  }

  void _showAdminCorrectionDialog(BuildContext context, DocumentSnapshot doc) {
    final d = doc.data() as ExpenseRecord;
    final titleCtrl =
        TextEditingController(text: (d['title'] ?? '').toString());
    final amtCtrl = TextEditingController(text: (d['amount'] ?? 0).toString());
    final noteCtrl =
        TextEditingController(text: (d['description'] ?? '').toString());

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Correct & Re-Approve Request'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Accountant Note: ${d['rejectionReason'] ?? 'N/A'}',
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(
                    labelText: 'Title', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: amtCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Corrected Amount (Rs)',
                    border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                    labelText: 'Admin Note', border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final parsedAmt = double.tryParse(amtCtrl.text.trim());
              if (parsedAmt == null || parsedAmt <= 0) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Please enter a valid positive amount.'),
                    backgroundColor: Colors.red,
                  ),
                );
                return;
              }
              await doc.reference.update({
                'title': titleCtrl.text.trim(),
                'amount': parsedAmt,
                'description': noteCtrl.text.trim(),
                'status': 'approved_admin',
                'rejectionReason': '',
              });
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Re-Approve & Send to Accounts'),
          ),
        ],
      ),
    ).then((_) {
      titleCtrl.dispose();
      amtCtrl.dispose();
      noteCtrl.dispose();
    });
  }

  void _showAdminRejectDialog(BuildContext context, DocumentSnapshot doc) {
    final reasonCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject Request'),
        content: TextField(
          controller: reasonCtrl,
          decoration: const InputDecoration(
            labelText: 'Reason for Rejection (Optional)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              await doc.reference.update({
                'status': 'rejected',
                'rejectionReason': reasonCtrl.text.trim(),
              });
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Confirm Reject',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    ).then((_) => reasonCtrl.dispose());
  }

  void _showAddCategoryDialog(BuildContext context) {
    final catCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add New Category'),
        content: TextField(
          controller: catCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Category Name',
            hintText: 'e.g., Hostel & Mess, Library Books',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final name = catCtrl.text.trim();
              if (name.isEmpty) return;
              await FirebaseFirestore.instance.collection('categories').add({
                'orgId': OrganizationSession.currentOrgId,
                'name': name,
                'createdAt': FieldValue.serverTimestamp(),
              });
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Category "$name" added successfully.'),
                    backgroundColor: Colors.green,
                  ),
                );
              }
            },
            child: const Text('Add Category'),
          ),
        ],
      ),
    ).then((_) => catCtrl.dispose());
  }

  Widget _buildQuickMenuTile({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    String? badge,
  }) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, color: color, size: 22),
                  ),
                  if (badge != null && badge.isNotEmpty)
                    Positioned(
                      right: -6,
                      top: -4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          badge,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMiniCountCard({
    required String label,
    required String count,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: color.withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Icon(icon, color: color, size: 20),
                    Icon(Icons.arrow_forward_ios,
                        size: 11, color: Colors.grey.shade400),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  count,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Colors.black54,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('expenses')
          .orderBy('createdAt', descending: true)
          .snapshots(),
      builder: (context, expSnap) {
        return StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance.collection('users').snapshots(),
          builder: (context, userSnap) {
            return StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('departments')
                  .orderBy('name')
                  .snapshots(),
              builder: (context, deptSnap) {
                return StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('categories')
                      .orderBy('name')
                      .snapshots(),
                  builder: (context, catSnap) {
                    if (!expSnap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }

                    final activeOrgId = OrganizationSession.currentOrgId;
                    final expenseDocs = expSnap.data!.docs
                        .where((doc) => docMatchesOrg(
                            doc.data() as ExpenseRecord, activeOrgId))
                        .toList();
                    final userDocs = (userSnap.data?.docs ??
                            <QueryDocumentSnapshot>[])
                        .where((doc) {
                          final u = doc.data() as ExpenseRecord;
                          if (u['role'] == 'super_admin') return false;
                          return docMatchesOrg(u, activeOrgId);
                        })
                        .toList();
                    final deptDocs = (deptSnap.data?.docs ??
                            <QueryDocumentSnapshot>[])
                        .where((doc) => docMatchesOrg(
                            doc.data() as ExpenseRecord, activeOrgId))
                        .toList();
                    final customCatDocs = (catSnap.data?.docs ??
                            <QueryDocumentSnapshot>[])
                        .where((doc) => docMatchesOrg(
                            doc.data() as ExpenseRecord, activeOrgId))
                        .toList();
                    final allCategories =
                        mergeCategories(catSnap.data, orgId: activeOrgId);

                    double todayTotal = 0;
                    double monthTotal = 0;
                    double totalPaid = 0;
                    double pendingTotal = 0;
                    int pendingCount = 0;
                    int rejectedByAccCount = 0;
                    final Map<String, double> deptTotals = {};
                    final Map<String, double> deptPaidTotals = {};
                    final Map<String, int> deptCounts = {};
                    final Map<String, double> catTotals = {};
                    final Map<String, double> catPaidTotals = {};
                    final Map<String, int> catCounts = {};
                    final now = DateTime.now();

                    for (final doc in expenseDocs) {
                      final data = doc.data() as ExpenseRecord;
                      final status = (data['status'] ?? '').toString();
                      final amt = ((data['amount'] ?? 0) as num).toDouble();
                      final paid =
                          ((data['paidAmount'] ?? 0) as num).toDouble();
                      final dept = (data['department'] ?? 'Other').toString();
                      final cat = (data['category'] ?? 'General').toString();
                      final isRejected = status == 'rejected' ||
                          status == 'rejected_accountant';

                      if (status == 'rejected_accountant') {
                        rejectedByAccCount++;
                      }
                      if (status == 'pending_admin') {
                        pendingTotal += amt;
                        pendingCount++;
                      }
                      totalPaid += paid;

                      if (!isRejected) {
                        deptTotals[dept] = (deptTotals[dept] ?? 0) + amt;
                        deptPaidTotals[dept] =
                            (deptPaidTotals[dept] ?? 0) + paid;
                        deptCounts[dept] = (deptCounts[dept] ?? 0) + 1;

                        catTotals[cat] = (catTotals[cat] ?? 0) + amt;
                        catPaidTotals[cat] = (catPaidTotals[cat] ?? 0) + paid;
                        catCounts[cat] = (catCounts[cat] ?? 0) + 1;

                        final ts = data['createdAt'] as Timestamp?;
                        if (ts != null) {
                          final dt = ts.toDate();
                          if (dt.year == now.year && dt.month == now.month) {
                            monthTotal += amt;
                            if (dt.day == now.day) {
                              todayTotal += amt;
                            }
                          }
                        }
                      }
                    }

                    final sortedDeptTotals = Map<String, double>.fromEntries(
                      deptTotals.entries.toList()
                        ..sort((a, b) => b.value.compareTo(a.value)),
                    );
                    final sortedCatTotals = Map<String, double>.fromEntries(
                      catTotals.entries.toList()
                        ..sort((a, b) => b.value.compareTo(a.value)),
                    );

                    final visibleDocs = expenseDocs.where((doc) {
                      final d = doc.data() as ExpenseRecord;
                      if (_statusFilter != 'All' &&
                          d['status'] != _statusFilter) {
                        return false;
                      }
                      if (_searchQuery.isNotEmpty) {
                        final q = _searchQuery.toLowerCase();
                        final hay =
                            '${d['title']} ${d['userName']} ${d['department']} ${d['category']}'
                                .toLowerCase();
                        if (!hay.contains(q)) return false;
                      }
                      return true;
                    }).toList();

                    return Column(
                      children: [
                        Material(
                          color: Colors.white,
                          elevation: 0.5,
                          child: TabBar(
                            controller: _dashTabCtrl,
                            isScrollable: true,
                            tabAlignment: TabAlignment.start,
                            labelColor: const Color(0xFF1B5E20),
                            unselectedLabelColor: Colors.black54,
                            indicatorColor: const Color(0xFF1B5E20),
                            labelStyle: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                            tabs: [
                              const Tab(
                                  icon: Icon(Icons.grid_view_rounded, size: 18),
                                  text: 'Overview'),
                              const Tab(
                                  icon: Icon(Icons.account_tree_outlined,
                                      size: 18),
                                  text: 'Dept-Wise Exp'),
                              const Tab(
                                  icon: Icon(Icons.pie_chart_outline, size: 18),
                                  text: 'Category-Wise Exp'),
                              Tab(
                                  icon: const Icon(Icons.badge_outlined,
                                      size: 18),
                                  text: 'Reg. Employees (${userDocs.length})'),
                              Tab(
                                  icon: const Icon(Icons.apartment_outlined,
                                      size: 18),
                                  text: 'Departments (${deptDocs.length})'),
                              Tab(
                                  icon:
                                      const Icon(Icons.label_outline, size: 18),
                                  text: 'Categories (${allCategories.length})'),
                              const Tab(
                                  icon: Icon(Icons.delete_sweep_outlined,
                                      size: 18),
                                  text: 'Delete Entries'),
                              const Tab(
                                  icon: Icon(Icons.backup_outlined, size: 18),
                                  text: 'Backup & Restore'),
                            ],
                          ),
                        ),
                        Expanded(
                          child: TabBarView(
                            controller: _dashTabCtrl,
                            children: [
                              // ===== TAB 0: OVERVIEW & ONE-TOUCH ACCESS =====
                              _buildOverviewTab(
                                context: context,
                                todayTotal: todayTotal,
                                monthTotal: monthTotal,
                                pendingTotal: pendingTotal,
                                pendingCount: pendingCount,
                                totalPaid: totalPaid,
                                rejectedByAccCount: rejectedByAccCount,
                                totalEmployees: userDocs.length,
                                totalDepartments: deptDocs.length,
                                totalCategories: allCategories.length,
                                visibleDocs: visibleDocs,
                              ),
                              // ===== TAB 1: DEPARTMENT-WISE EXPENSES =====
                              _buildDeptWiseExpTab(
                                sortedDeptTotals: sortedDeptTotals,
                                deptPaidTotals: deptPaidTotals,
                                deptCounts: deptCounts,
                              ),
                              // ===== TAB 2: CATEGORY-WISE EXPENSES =====
                              _buildCategoryWiseExpTab(
                                sortedCatTotals: sortedCatTotals,
                                catPaidTotals: catPaidTotals,
                                catCounts: catCounts,
                              ),
                              // ===== TAB 3: TOTAL REGISTERED EMPLOYEES =====
                              _buildRegEmployeesTab(userDocs),
                              // ===== TAB 4: TOTAL DEPARTMENTS =====
                              _buildDepartmentsSummaryTab(
                                deptDocs: deptDocs,
                                userDocs: userDocs,
                                deptTotals: deptTotals,
                                deptPaidTotals: deptPaidTotals,
                                deptCounts: deptCounts,
                              ),
                              // ===== TAB 5: TOTAL CATEGORIES =====
                              _buildCategoriesSummaryTab(
                                context: context,
                                allCategories: allCategories,
                                customCatDocs: customCatDocs,
                                catTotals: catTotals,
                                catCounts: catCounts,
                              ),
                              // ===== TAB 6: DELETE USER ENTRIES (PENDING / APPROVED / ARCHIVE) =====
                              const AdminDeleteEntriesTab(),
                              // ===== TAB 7: AUTO & MANUAL DAILY INCREMENTAL BACKUP & RESTORE =====
                              const AdminBackupRestoreTab(),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildOverviewTab({
    required BuildContext context,
    required double todayTotal,
    required double monthTotal,
    required double pendingTotal,
    required int pendingCount,
    required double totalPaid,
    required int rejectedByAccCount,
    required int totalEmployees,
    required int totalDepartments,
    required int totalCategories,
    required List<QueryDocumentSnapshot> visibleDocs,
  }) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: GradientStatCard(
                  title: "Today's Expenses",
                  value: 'Rs.${todayTotal.toStringAsFixed(0)}',
                  icon: Icons.today,
                  colors: const [Color(0xFF1B5E20), Color(0xFF43A047)],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GradientStatCard(
                  title: 'This Month',
                  value: 'Rs.${monthTotal.toStringAsFixed(0)}',
                  icon: Icons.calendar_month,
                  colors: const [Color(0xFF0D47A1), Color(0xFF1E88E5)],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: GradientStatCard(
                  title: 'Pending ($pendingCount)',
                  value: 'Rs.${pendingTotal.toStringAsFixed(0)}',
                  icon: Icons.pending_actions,
                  colors: const [Color(0xFFE65100), Color(0xFFFB8C00)],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GradientStatCard(
                  title: 'Total Paid',
                  value: 'Rs.${totalPaid.toStringAsFixed(0)}',
                  icon: Icons.payments,
                  colors: const [Color(0xFF4A148C), Color(0xFF8E24AA)],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _buildMiniCountCard(
                label: 'Reg. Employees',
                count: '$totalEmployees',
                icon: Icons.badge_rounded,
                color: const Color(0xFF1565C0),
                onTap: () => _dashTabCtrl.animateTo(3),
              ),
              const SizedBox(width: 8),
              _buildMiniCountCard(
                label: 'Departments',
                count: '$totalDepartments',
                icon: Icons.apartment_rounded,
                color: const Color(0xFF1B5E20),
                onTap: () => _dashTabCtrl.animateTo(4),
              ),
              const SizedBox(width: 8),
              _buildMiniCountCard(
                label: 'Categories',
                count: '$totalCategories',
                icon: Icons.category_rounded,
                color: const Color(0xFF6A1B9A),
                onTap: () => _dashTabCtrl.animateTo(5),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'One-Touch Quick Access',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.12,
            children: [
              _buildQuickMenuTile(
                label: 'Dept-Wise Exp',
                icon: Icons.bar_chart_rounded,
                color: const Color(0xFF1E88E5),
                onTap: () => _dashTabCtrl.animateTo(1),
              ),
              _buildQuickMenuTile(
                label: 'Category Exp',
                icon: Icons.pie_chart_rounded,
                color: const Color(0xFF00897B),
                onTap: () => _dashTabCtrl.animateTo(2),
              ),
              _buildQuickMenuTile(
                label: 'Dept View',
                icon: Icons.folder_shared_rounded,
                color: const Color(0xFF3949AB),
                onTap: () => widget.onNavigateToTab(1),
              ),
              _buildQuickMenuTile(
                label: 'Manage Depts',
                icon: Icons.apartment_rounded,
                color: const Color(0xFF2E7D32),
                badge: '$totalDepartments',
                onTap: () => widget.onNavigateToTab(2),
              ),
              _buildQuickMenuTile(
                label: 'Manage Users',
                icon: Icons.people_rounded,
                color: const Color(0xFFE65100),
                badge: '$totalEmployees',
                onTap: () => widget.onNavigateToTab(3),
              ),
              _buildQuickMenuTile(
                label: 'Reports & Print',
                icon: Icons.print_rounded,
                color: const Color(0xFF6A1B9A),
                onTap: () => widget.onNavigateToTab(4),
              ),
              _buildQuickMenuTile(
                label: 'Delete Entries',
                icon: Icons.delete_sweep_rounded,
                color: const Color(0xFFC62828),
                onTap: () => _dashTabCtrl.animateTo(6),
              ),
              _buildQuickMenuTile(
                label: 'Backup & Restore',
                icon: Icons.backup_rounded,
                color: const Color(0xFF00695C),
                onTap: () => _dashTabCtrl.animateTo(7),
              ),
              _buildQuickMenuTile(
                label: 'Bulk Excel',
                icon: Icons.table_view_rounded,
                color: const Color(0xFF1B5E20),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const BulkExcelScreen()),
                ),
              ),
            ],
          ),
          if (rejectedByAccCount > 0) ...[
            const SizedBox(height: 10),
            Card(
              color: Colors.red.shade50,
              child: ListTile(
                leading: const Icon(Icons.warning_amber_rounded,
                    color: Colors.red),
                title: Text(
                  '$rejectedByAccCount Request(s) Rejected by Accountant',
                  style: const TextStyle(
                      color: Colors.red, fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                    'Tap here to view and use "Correct & Re-Approve" to resend.'),
                onTap: () =>
                    setState(() => _statusFilter = 'rejected_accountant'),
              ),
            ),
          ],
          const SizedBox(height: 14),
          const Text(
            'Expense Approval Queue',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search employee, dept, title...',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String>(
                  value: _statusFilter,
                  isDense: true,
                  decoration: const InputDecoration(
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All')),
                    DropdownMenuItem(
                        value: 'pending_admin', child: Text('Pending')),
                    DropdownMenuItem(
                        value: 'rejected_accountant',
                        child: Text('Acc Rejected')),
                    DropdownMenuItem(
                        value: 'approved_admin', child: Text('Approved')),
                    DropdownMenuItem(value: 'paid', child: Text('Paid')),
                    DropdownMenuItem(
                        value: 'rejected', child: Text('Admin Rejected')),
                  ],
                  onChanged: (v) => setState(() => _statusFilter = v ?? 'All'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (visibleDocs.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Center(
                  child: Text('No expense requests match the current filter.'),
                ),
              ),
            )
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: visibleDocs.length,
              itemBuilder: (context, i) {
                final doc = visibleDocs[i];
                final d = doc.data() as ExpenseRecord;
                final ts = d['createdAt'] as Timestamp?;
                final dept = (d['department'] ?? '').toString();
                final status = (d['status'] ?? '').toString();
                final reason = (d['rejectionReason'] ?? '').toString();
                final receiptUrl = (d['receiptUrl'] ?? '').toString().trim();
                final receiptTitle = '${d['department']}_${d['title']}';

                return Card(
                  margin: const EdgeInsets.symmetric(vertical: 5),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 16,
                              backgroundColor: getDepartmentColor(dept),
                              child: Icon(getDepartmentIcon(dept),
                                  color: Colors.white, size: 18),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${d['title']} - Rs.${d['amount']}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 15),
                              ),
                            ),
                            buildStatusBadge(status),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                            'By: ${d['userName']} ($dept) | ${d['category'] ?? ''}'),
                        Text(
                          'Time: ${formatDateTime(ts)} | Paid: Rs.${d['paidAmount']} (${d['paymentMode']})',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black54),
                        ),
                        if (reason.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              status == 'rejected_accountant'
                                  ? 'Accountant Rejection Note: $reason'
                                  : 'Admin Rejection Note: $reason',
                              style: const TextStyle(
                                  color: Colors.red,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (receiptUrl.isNotEmpty) ...[
                              TextButton.icon(
                                icon: const Icon(Icons.receipt),
                                label: const Text('View / Download Receipt'),
                                onPressed: () => showReceiptDialog(
                                  context,
                                  receiptUrl,
                                  receiptTitle,
                                  expenseRef: doc.reference,
                                  canDelete: true,
                                ),
                              ),
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                    foregroundColor: Colors.red),
                                icon:
                                    const Icon(Icons.delete_outline, size: 18),
                                label: const Text('Delete Receipt'),
                                onPressed: () => confirmAndDeleteReceipt(
                                  context,
                                  doc.reference,
                                  (d['title'] ?? '').toString(),
                                ),
                              ),
                            ] else
                              const Padding(
                                padding: EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 6),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.no_photography_outlined,
                                        size: 16, color: Colors.grey),
                                    SizedBox(width: 4),
                                    Text(
                                      'Receipt Deleted',
                                      style: TextStyle(
                                          fontSize: 12, color: Colors.grey),
                                    ),
                                  ],
                                ),
                              ),
                            if (status == 'pending_admin') ...[
                              FilledButton(
                                onPressed: () => doc.reference
                                    .update({'status': 'approved_admin'}),
                                child: const Text('Approve'),
                              ),
                              OutlinedButton(
                                onPressed: () =>
                                    _showAdminRejectDialog(context, doc),
                                child: const Text('Reject'),
                              ),
                            ],
                            if (status == 'rejected_accountant')
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.orange.shade800),
                                onPressed: () =>
                                    _showAdminCorrectionDialog(context, doc),
                                icon: const Icon(Icons.edit,
                                    color: Colors.white, size: 16),
                                label: const Text(
                                  'Correct & Re-Approve',
                                  style: TextStyle(color: Colors.white),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildDeptWiseExpTab({
    required Map<String, double> sortedDeptTotals,
    required Map<String, double> deptPaidTotals,
    required Map<String, int> deptCounts,
  }) {
    final totalAll = sortedDeptTotals.values.fold<double>(0, (s, v) => s + v);
    final entries = sortedDeptTotals.entries.toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            color: const Color(0xFFE8F5E9),
            elevation: 0,
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFF1B5E20),
                child: Icon(Icons.account_tree_rounded, color: Colors.white),
              ),
              title: const Text(
                'Department-Wise Expenses',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                '${entries.length} Active Departments • Total Spend: Rs.${totalAll.toStringAsFixed(0)}',
              ),
              trailing: TextButton(
                onPressed: () => widget.onNavigateToTab(1),
                child: const Text('All Bills'),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (entries.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                    child: Text('No department expense data available yet.')),
              ),
            )
          else ...[
            GraphicalBreakdownCard(
              heading: 'Department-Wise Expense Breakdown',
              values: sortedDeptTotals,
              palette: const [
                Color(0xFF1E88E5),
                Color(0xFF43A047),
                Color(0xFFFB8C00),
                Color(0xFF8E24AA),
                Color(0xFFE53935),
                Color(0xFF00897B),
              ],
            ),
            const SizedBox(height: 8),
            ...entries.map((e) {
              final dept = e.key;
              final claimed = e.value;
              final paid = deptPaidTotals[dept] ?? 0;
              final count = deptCounts[dept] ?? 0;
              final color = getDepartmentColor(dept);
              return Card(
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: color,
                    child: Icon(getDepartmentIcon(dept),
                        color: Colors.white, size: 20),
                  ),
                  title: Text(dept,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                    '$count Request(s) • Paid: Rs.${paid.toStringAsFixed(0)} • Pending: Rs.${(claimed - paid).clamp(0, double.infinity).toStringAsFixed(0)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: Text(
                    'Rs.${claimed.toStringAsFixed(0)}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: color,
                    ),
                  ),
                  onTap: () => widget.onNavigateToTab(1),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildCategoryWiseExpTab({
    required Map<String, double> sortedCatTotals,
    required Map<String, double> catPaidTotals,
    required Map<String, int> catCounts,
  }) {
    final totalAll = sortedCatTotals.values.fold<double>(0, (s, v) => s + v);
    final entries = sortedCatTotals.entries.toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            color: const Color(0xFFE0F2F1),
            elevation: 0,
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFF00695C),
                child: Icon(Icons.pie_chart_rounded, color: Colors.white),
              ),
              title: const Text(
                'Category-Wise Expenses',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                '${entries.length} Active Categories • Total Spend: Rs.${totalAll.toStringAsFixed(0)}',
              ),
              trailing: TextButton(
                onPressed: () => widget.onNavigateToTab(4),
                child: const Text('Reports'),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (entries.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                    child: Text('No category expense data available yet.')),
              ),
            )
          else ...[
            GraphicalBreakdownCard(
              heading: 'Category-Wise Spend Analytics',
              values: sortedCatTotals,
              palette: const [
                Color(0xFF00897B),
                Color(0xFF3949AB),
                Color(0xFFD81B60),
                Color(0xFFF4511E),
                Color(0xFF43A047),
              ],
            ),
            const SizedBox(height: 8),
            ...entries.map((e) {
              final cat = e.key;
              final claimed = e.value;
              final paid = catPaidTotals[cat] ?? 0;
              final count = catCounts[cat] ?? 0;
              final pct = totalAll > 0
                  ? ((claimed / totalAll) * 100).toStringAsFixed(1)
                  : '0.0';
              return Card(
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFF00695C),
                    child: Icon(getCategoryIcon(cat),
                        color: Colors.white, size: 20),
                  ),
                  title: Text(cat,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                    '$count Request(s) • Paid: Rs.${paid.toStringAsFixed(0)} • Share: $pct%',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: Text(
                    'Rs.${claimed.toStringAsFixed(0)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: Color(0xFF00695C),
                    ),
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildRegEmployeesTab(List<QueryDocumentSnapshot> userDocs) {
    int employeeCount = 0;
    int accountantCount = 0;
    int adminCount = 0;
    for (final doc in userDocs) {
      final u = doc.data() as ExpenseRecord;
      final role = (u['role'] ?? 'employee').toString();
      if (role == 'admin') {
        adminCount++;
      } else if (role == 'accountant') {
        accountantCount++;
      } else {
        employeeCount++;
      }
    }

    final filteredUsers = userDocs.where((doc) {
      if (_empSearchQuery.trim().isEmpty) return true;
      final u = doc.data() as ExpenseRecord;
      final q = _empSearchQuery.toLowerCase();
      final hay = '${u['name']} ${u['email']} ${u['department']} ${u['role']}'
          .toLowerCase();
      return hay.contains(q);
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            color: const Color(0xFFE3F2FD),
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const CircleAvatar(
                        backgroundColor: Color(0xFF1565C0),
                        child: Icon(Icons.people_rounded, color: Colors.white),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Total Registered Employees: ${userDocs.length}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              'Employees: $employeeCount • Accountants: $accountantCount • Admins: $adminCount',
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.black54),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => widget.onNavigateToTab(3),
                        icon: const Icon(Icons.person_add, size: 16),
                        label: const Text('Manage'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            decoration: const InputDecoration(
              hintText: 'Search registered employee by name, dept, or email...',
              prefixIcon: Icon(Icons.search),
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _empSearchQuery = v),
          ),
          const SizedBox(height: 8),
          if (filteredUsers.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('No registered employees found.')),
              ),
            )
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filteredUsers.length,
              itemBuilder: (context, i) {
                final u = filteredUsers[i].data() as ExpenseRecord;
                final name = (u['name'] ?? 'Unknown').toString();
                final dept = (u['department'] ?? 'Unassigned').toString();
                final role = (u['role'] ?? 'employee').toString();
                final email = (u['email'] ?? '').toString();
                final photoUrl = (u['photoUrl'] ?? '').toString();
                final lastLogin = u['lastLoginAt'] as Timestamp?;
                return Card(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  child: ListTile(
                    leading: buildUserAvatar(
                      photoUrl: photoUrl,
                      fallbackName: name,
                      bgColor: getDepartmentColor(dept),
                      radius: 20,
                    ),
                    title: Text(name,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      '$dept • $email\nLast Login: ${formatDateTime(lastLogin)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    isThreeLine: true,
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: role == 'admin'
                            ? Colors.purple.shade50
                            : role == 'accountant'
                                ? Colors.blue.shade50
                                : Colors.green.shade50,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        role.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: role == 'admin'
                              ? Colors.purple.shade800
                              : role == 'accountant'
                                  ? Colors.blue.shade800
                                  : Colors.green.shade800,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildDepartmentsSummaryTab({
    required List<QueryDocumentSnapshot> deptDocs,
    required List<QueryDocumentSnapshot> userDocs,
    required Map<String, double> deptTotals,
    required Map<String, double> deptPaidTotals,
    required Map<String, int> deptCounts,
  }) {
    final Map<String, int> staffPerDept = {};
    for (final doc in userDocs) {
      final u = doc.data() as ExpenseRecord;
      final d = (u['department'] ?? '').toString();
      if (d.isNotEmpty) {
        staffPerDept[d] = (staffPerDept[d] ?? 0) + 1;
      }
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            color: const Color(0xFFE8F5E9),
            elevation: 0,
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFF1B5E20),
                child: Icon(Icons.apartment_rounded, color: Colors.white),
              ),
              title: Text(
                'Total Departments: ${deptDocs.length}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: const Text(
                  'Registered BAMS College & Hospital Departments'),
              trailing: FilledButton.tonalIcon(
                onPressed: () => widget.onNavigateToTab(2),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Manage'),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (deptDocs.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('No departments registered yet.')),
              ),
            )
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: deptDocs.length,
              itemBuilder: (context, i) {
                final data = deptDocs[i].data() as ExpenseRecord;
                final name = (data['name'] ?? '').toString();
                final staffCount = staffPerDept[name] ?? 0;
                final reqCount = deptCounts[name] ?? 0;
                final totalSpent = deptTotals[name] ?? 0;
                final totalPaid = deptPaidTotals[name] ?? 0;
                final color = getDepartmentColor(name);
                return Card(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: color,
                      child: Icon(getDepartmentIcon(name),
                          color: Colors.white, size: 20),
                    ),
                    title: Text(name,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      'Staff: $staffCount • Requests: $reqCount • Paid: Rs.${totalPaid.toStringAsFixed(0)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Text(
                      'Rs.${totalSpent.toStringAsFixed(0)}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                    onTap: () => widget.onNavigateToTab(1),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildCategoriesSummaryTab({
    required BuildContext context,
    required List<String> allCategories,
    required List<QueryDocumentSnapshot> customCatDocs,
    required Map<String, double> catTotals,
    required Map<String, int> catCounts,
  }) {
    final Map<String, DocumentReference> customCatRefs = {};
    for (final doc in customCatDocs) {
      final d = doc.data() as ExpenseRecord;
      final n = (d['name'] ?? '').toString().trim();
      if (n.isNotEmpty) customCatRefs[n.toLowerCase()] = doc.reference;
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            color: const Color(0xFFF3E5F5),
            elevation: 0,
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFF6A1B9A),
                child: Icon(Icons.category_rounded, color: Colors.white),
              ),
              title: Text(
                'Total Categories: ${allCategories.length}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                '${expenseCategories.length} Default • ${customCatDocs.length} Custom',
              ),
              trailing: FilledButton.tonalIcon(
                onPressed: () => _showAddCategoryDialog(context),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add'),
              ),
            ),
          ),
          const SizedBox(height: 8),
          ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: allCategories.length,
            itemBuilder: (context, i) {
              final name = allCategories[i];
              final reqCount = catCounts[name] ?? 0;
              final spent = catTotals[name] ?? 0;
              final customRef = customCatRefs[name.toLowerCase()];
              return Card(
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFF6A1B9A),
                    child: Icon(getCategoryIcon(name),
                        color: Colors.white, size: 20),
                  ),
                  title: Text(name,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                    '$reqCount Expense(s) • Total: Rs.${spent.toStringAsFixed(0)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: customRef != null
                      ? IconButton(
                          icon: const Icon(Icons.delete_outline,
                              color: Colors.red),
                          tooltip: 'Delete Custom Category',
                          onPressed: () => customRef.delete(),
                        )
                      : const Chip(
                          label:
                              Text('Default', style: TextStyle(fontSize: 10)),
                          visualDensity: VisualDensity.compact,
                        ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

// ---------- TAB 2: DEPARTMENT-WISE ALL REQUESTS & RECEIPT DOWNLOAD ----------
class AdminDepartmentWiseViewTab extends StatefulWidget {
  final bool isAdmin;
  const AdminDepartmentWiseViewTab({super.key, this.isAdmin = false});

  @override
  State<AdminDepartmentWiseViewTab> createState() =>
      _AdminDepartmentWiseViewTabState();
}

class _AdminDepartmentWiseViewTabState
    extends State<AdminDepartmentWiseViewTab> {
  String _selectedDept = 'All';

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('departments')
                .orderBy('name')
                .snapshots(),
            builder: (context, snap) {
              final List<String> depts = <String>[
                'All',
                ...(snap.data?.docs
                        .where((doc) => docMatchesOrg(
                            doc.data() as ExpenseRecord,
                            OrganizationSession.currentOrgId))
                        .map((d) => d['name'].toString())
                        .toList() ??
                    <String>[]),
              ];
              return DropdownButtonFormField<String>(
                value: depts.contains(_selectedDept) ? _selectedDept : 'All',
                decoration: const InputDecoration(
                  labelText: 'Select Department (View All Requests)',
                  border: OutlineInputBorder(),
                ),
                items: depts
                    .map((d) => DropdownMenuItem<String>(
                          value: d,
                          child: Row(
                            children: [
                              Icon(getDepartmentIcon(d),
                                  size: 18, color: getDepartmentColor(d)),
                              const SizedBox(width: 8),
                              Text(d),
                            ],
                          ),
                        ))
                    .toList(),
                onChanged: (v) => setState(() => _selectedDept = v ?? 'All'),
              );
            },
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('expenses')
                .orderBy('createdAt', descending: true)
                .snapshots(),
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final filtered = snap.data!.docs.where((doc) {
                final d = doc.data() as ExpenseRecord;
                if (!docMatchesOrg(d, OrganizationSession.currentOrgId)) {
                  return false;
                }
                if (_selectedDept == 'All') return true;
                return d['department'] == _selectedDept;
              }).toList();

              double deptTotal = 0;
              double deptPaid = 0;
              for (var doc in filtered) {
                final d = doc.data() as ExpenseRecord;
                deptTotal += ((d['amount'] ?? 0) as num).toDouble();
                deptPaid += ((d['paidAmount'] ?? 0) as num).toDouble();
              }

              return Column(
                children: [
                  Card(
                    margin: const EdgeInsets.symmetric(horizontal: 12),
                    color: getDepartmentColor(_selectedDept)
                        .withValues(alpha: 0.12),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: getDepartmentColor(_selectedDept),
                        child: Icon(getDepartmentIcon(_selectedDept),
                            color: Colors.white),
                      ),
                      title: Text(
                        '$_selectedDept Summary (${filtered.length} Requests)',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        'Total Claimed: Rs.${deptTotal.toStringAsFixed(0)} | Paid: Rs.${deptPaid.toStringAsFixed(0)}',
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(
                            child: Text(
                                'No expense requests found for this department.'),
                          )
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (context, i) {
                              final doc = filtered[i];
                              final d = doc.data() as ExpenseRecord;
                              final ts = d['createdAt'] as Timestamp?;
                              final dtStr = formatDateTime(ts);
                              final receiptUrl =
                                  (d['receiptUrl'] ?? '').toString().trim();
                              return Card(
                                margin: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 5),
                                child: ListTile(
                                  title: Text(
                                    '${d['title']} - Rs.${d['amount']}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold),
                                  ),
                                  subtitle: Text(
                                    '${d['userName']} (${d['department']})\n$dtStr | Status: ${d['status']} | Paid: Rs.${d['paidAmount']}',
                                  ),
                                  isThreeLine: true,
                                  trailing: receiptUrl.isNotEmpty
                                      ? Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              icon: const Icon(
                                                  Icons.download_for_offline,
                                                  color: Colors.green,
                                                  size: 28),
                                              tooltip:
                                                  'View & Download Receipt',
                                              onPressed: () =>
                                                  showReceiptDialog(
                                                context,
                                                receiptUrl,
                                                '${d['department']}_${d['title']}',
                                                expenseRef: doc.reference,
                                                canDelete: widget.isAdmin,
                                              ),
                                            ),
                                            if (widget.isAdmin)
                                              IconButton(
                                                icon: const Icon(
                                                    Icons.delete_outline,
                                                    color: Colors.red,
                                                    size: 24),
                                                tooltip: 'Delete Receipt',
                                                onPressed: () =>
                                                    confirmAndDeleteReceipt(
                                                  context,
                                                  doc.reference,
                                                  (d['title'] ?? '').toString(),
                                                ),
                                              ),
                                          ],
                                        )
                                      : const Tooltip(
                                          message: 'Receipt Deleted',
                                          child: Icon(
                                            Icons.no_photography_outlined,
                                            color: Colors.grey,
                                          ),
                                        ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

// ---------- TAB 3: DYNAMIC BAMS DEPARTMENTS TAB ----------
class AdminDepartmentsTab extends StatefulWidget {
  const AdminDepartmentsTab({super.key});

  @override
  State<AdminDepartmentsTab> createState() => _AdminDepartmentsTabState();
}

class _AdminDepartmentsTabState extends State<AdminDepartmentsTab> {
  final _deptCtrl = TextEditingController();

  Future<void> _addDepartment() async {
    final name = _deptCtrl.text.trim();
    if (name.isEmpty) return;
    await FirebaseFirestore.instance.collection('departments').add({
      'orgId': OrganizationSession.currentOrgId,
      'name': name,
      'createdAt': FieldValue.serverTimestamp(),
    });
    _deptCtrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Card(
            color: const Color(0xFFE8F5E9),
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.upload_file_rounded,
                  color: Color(0xFF1B5E20)),
              title: const Text(
                'Bulk Import / Export Departments (Excel)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              trailing: const Icon(Icons.arrow_forward_ios, size: 15),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      const BulkExcelScreen(initialExportScope: 'departments'),
                ),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _deptCtrl,
                  decoration: const InputDecoration(
                    labelText: 'BAMS Department Name (e.g., Panchakarma, OPD)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton.icon(
                onPressed: _addDepartment,
                icon: const Icon(Icons.add),
                label: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('departments')
                  .orderBy('name')
                  .snapshots(),
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final docs = snap.data!.docs
                    .where((doc) => docMatchesOrg(
                        doc.data() as ExpenseRecord,
                        OrganizationSession.currentOrgId))
                    .toList();
                if (docs.isEmpty) {
                  return const Center(
                      child:
                          Text('No departments have been added yet.'));
                }
                return ListView.builder(
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final doc = docs[i];
                    final name = doc['name'].toString();
                    final color = getDepartmentColor(name);
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: color,
                          child: Icon(getDepartmentIcon(name),
                              color: Colors.white),
                        ),
                        title: Text(name,
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: const Text('BAMS College Department'),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete, color: Colors.red),
                          onPressed: () => doc.reference.delete(),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ---------- TAB 4: ADMIN USER CREATION WITH PROFILE PHOTO & AUDIT LOG ----------
class AdminUsersTab extends StatefulWidget {
  const AdminUsersTab({super.key});

  @override
  State<AdminUsersTab> createState() => _AdminUsersTabState();
}

class _AdminUsersTabState extends State<AdminUsersTab> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  String? _selectedDept;
  String _selectedRole = 'employee';
  File? _profileImage;
  bool _creating = false;

  Future<void> _pickUserPhoto(ImageSource source) async {
    final picked = await ImagePicker().pickImage(source: source);
    if (picked != null) {
      setState(() => _profileImage = File(picked.path));
    }
  }

  Future<void> _updateExistingUserPhoto(DocumentSnapshot userDoc) async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Uploading profile photo...')),
      );
    }
    final url = await compressAndUploadImage(
      File(picked.path),
      prefix: 'rpam_avatar',
      maxDim: 512,
    );
    if (url != null) {
      await userDoc.reference.update({'photoUrl': url});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Profile Photo Updated!'),
            backgroundColor: Colors.green,
          ),
        );
      }
    }
  }

  Future<void> _createUser() async {
    if (_nameCtrl.text.isEmpty ||
        _emailCtrl.text.isEmpty ||
        _passCtrl.text.length < 6 ||
        _selectedDept == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text(
                'Please fill in all details and enter a password with at least 6 characters.')),
      );
      return;
    }
    setState(() => _creating = true);
    FirebaseApp? tempApp;
    try {
      String uploadedPhotoUrl = '';
      if (_profileImage != null) {
        final url = await compressAndUploadImage(
          _profileImage!,
          prefix: 'rpam_avatar',
          maxDim: 512,
        );
        if (url != null) uploadedPhotoUrl = url;
      }

      tempApp = await Firebase.initializeApp(
          name: 'TempCreate', options: Firebase.app().options);
      final cred = await FirebaseAuth.instanceFor(app: tempApp)
          .createUserWithEmailAndPassword(
        email: _emailCtrl.text.trim(),
        password: _passCtrl.text.trim(),
      );
      await FirebaseFirestore.instance
          .collection('users')
          .doc(cred.user!.uid)
          .set({
        'orgId': OrganizationSession.currentOrgId,
        'uid': cred.user!.uid,
        'name': _nameCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'department': _selectedDept,
        'role': _selectedRole,
        'photoUrl': uploadedPhotoUrl,
        'lastDevice': 'Not logged in yet',
        'lastIp': '-',
      });
      _nameCtrl.clear();
      _emailCtrl.clear();
      _passCtrl.clear();
      setState(() => _profileImage = null);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Account Created Successfully!'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      await tempApp?.delete();
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _exportLoginAuditPdf(List<QueryDocumentSnapshot> logs) async {
    final header =
        await buildPdfLetterhead('User Login Audit Log (Time, Device & IP)');
    final pdf = pw.Document();
    pdf.addPage(
      pw.MultiPage(
        build: (context) => [
          header,
          pw.TableHelper.fromTextArray(
            headers: [
              'User Name',
              'Dept / Role',
              'Login Time',
              'Device',
              'IP Address'
            ],
            data: logs.map((doc) {
              final d = doc.data() as ExpenseRecord;
              final ts = d['loginAt'] as Timestamp?;
              return [
                (d['name'] ?? '').toString(),
                '${d['department']} (${d['role']})',
                formatDateTime(ts),
                (d['device'] ?? '').toString(),
                (d['ipAddress'] ?? '').toString(),
              ];
            }).toList(),
          ),
        ],
      ),
    );
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/RPAM_Login_Audit_Report.pdf');
    await file.writeAsBytes(await pdf.save());
    await Share.shareXFiles([XFile(file.path)],
        text: 'RPAM User Login Audit Report');
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            color: const Color(0xFFE8F5E9),
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 14),
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFF1B5E20),
                child: Icon(Icons.upload_file_rounded, color: Colors.white),
              ),
              title: const Text(
                'Bulk Register Users via Excel',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              subtitle: const Text(
                'Import or export users (Name, Email, Password, Dept, Role) in bulk',
                style: TextStyle(fontSize: 12),
              ),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      const BulkExcelScreen(initialExportScope: 'users'),
                ),
              ),
            ),
          ),
          const Text(
            'Create New Employee / Accountant',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          // PROFILE IMAGE PICKER FOR NEW EMPLOYEE / ACCOUNTANT
          Center(
            child: Column(
              children: [
                CircleAvatar(
                  radius: 40,
                  backgroundColor: Colors.green.shade100,
                  backgroundImage: _profileImage != null
                      ? FileImage(_profileImage!)
                      : null,
                  child: _profileImage == null
                      ? const Icon(Icons.person_add_alt_1,
                          size: 38, color: Color(0xFF1B5E20))
                      : null,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _pickUserPhoto(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt, size: 16),
                      label: const Text('Camera Photo'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _pickUserPhoto(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library, size: 16),
                      label: const Text('Gallery Photo'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(
                labelText: 'Full Name', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _emailCtrl,
            decoration: const InputDecoration(
                labelText: 'Email ID', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _passCtrl,
            decoration: const InputDecoration(
                labelText: 'Initial Password', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('departments')
                .orderBy('name')
                .snapshots(),
            builder: (context, snap) {
              final List<String> depts = snap.data?.docs
                      .where((doc) => docMatchesOrg(
                          doc.data() as ExpenseRecord,
                          OrganizationSession.currentOrgId))
                      .map((d) => d['name'].toString())
                      .toList() ??
                  <String>[];
              return DropdownButtonFormField<String>(
                value: depts.contains(_selectedDept) ? _selectedDept : null,
                decoration: const InputDecoration(
                    labelText: 'Select Department',
                    border: OutlineInputBorder()),
                items: depts
                    .map((d) =>
                        DropdownMenuItem<String>(value: d, child: Text(d)))
                    .toList(),
                onChanged: (v) => setState(() => _selectedDept = v),
              );
            },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: _selectedRole,
            decoration: const InputDecoration(
                labelText: 'Role', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'employee', child: Text('Normal Employee')),
              DropdownMenuItem(value: 'accountant', child: Text('Accountant')),
            ],
            onChanged: (v) => setState(() => _selectedRole = v ?? 'employee'),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton(
              onPressed: _creating ? null : _createUser,
              child: _creating
                  ? const CircularProgressIndicator()
                  : const Text('Create User ID'),
            ),
          ),
          const Divider(height: 30),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'All Users & Last Login Device/IP',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
              StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('login_logs')
                    .orderBy('loginAt', descending: true)
                    .limit(100)
                    .snapshots(),
                builder: (context, logSnap) {
                  final logs = (logSnap.data?.docs ?? <QueryDocumentSnapshot>[])
                      .where((doc) => docMatchesOrg(
                          doc.data() as ExpenseRecord,
                          OrganizationSession.currentOrgId))
                      .toList();
                  return OutlinedButton.icon(
                    onPressed:
                        logs.isEmpty ? null : () => _exportLoginAuditPdf(logs),
                    icon: const Icon(Icons.security, size: 16),
                    label: const Text('Login Log PDF'),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance.collection('users').snapshots(),
            builder: (context, snap) {
              if (!snap.hasData) return const CircularProgressIndicator();
              final orgUsers = snap.data!.docs.where((doc) {
                final u = doc.data() as ExpenseRecord;
                if (u['role'] == 'super_admin') return false;
                return docMatchesOrg(u, OrganizationSession.currentOrgId);
              }).toList();
              return ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: orgUsers.length,
                itemBuilder: (context, i) {
                  final userDoc = orgUsers[i];
                  final u = userDoc.data() as ExpenseRecord;
                  final dept = (u['department'] ?? '').toString();
                  final userName = (u['name'] ?? '').toString();
                  final photoUrl = (u['photoUrl'] ?? '').toString();
                  final lastLogin = u['lastLoginAt'] as Timestamp?;
                  final lastDevice =
                      (u['lastDevice'] ?? 'Not logged in').toString();
                  final lastIp = (u['lastIp'] ?? '-').toString();

                  return Card(
                    margin: const EdgeInsets.symmetric(vertical: 5),
                    child: ListTile(
                      leading: GestureDetector(
                        onTap: () => _updateExistingUserPhoto(userDoc),
                        child: Stack(
                          children: [
                            buildUserAvatar(
                              photoUrl: photoUrl,
                              fallbackName: userName,
                              bgColor: getDepartmentColor(dept),
                              radius: 22,
                            ),
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Container(
                                padding: const EdgeInsets.all(2),
                                decoration: const BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.camera_alt,
                                    size: 12, color: Colors.black87),
                              ),
                            ),
                          ],
                        ),
                      ),
                      title: Text('$userName (${u['role']})',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(
                        '$dept | ${u['email']}\nLast Login: ${formatDateTime(lastLogin)}\nDevice: $lastDevice | IP: $lastIp',
                        style: const TextStyle(fontSize: 12),
                      ),
                      isThreeLine: true,
                      trailing: TextButton(
                        child: const Text('Reset Pass'),
                        onPressed: () async {
                          await FirebaseAuth.instance.sendPasswordResetEmail(
                              email: u['email'].toString());
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                    'Password reset link has been sent to ${u['email']}.'),
                              ),
                            );
                          }
                        },
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}

// ==================== FORMATTED REPORT GENERATORS (PDF, EXCEL, WORD) ====================
enum ReportFormat { pdf, excel, word }

String _sanitizeFilePart(String input) {
  final cleaned = input.trim().replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_');
  return cleaned.isEmpty ? 'All' : cleaned;
}

String _xmlEscape(String input) {
  return input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

String _formatStatusText(String status) {
  switch (status) {
    case 'pending_admin':
      return 'Pending Admin';
    case 'approved_admin':
      return 'Approved';
    case 'paid':
      return 'Paid';
    case 'rejected':
      return 'Admin Rejected';
    case 'rejected_accountant':
      return 'Accountant Rejected';
    default:
      return status;
  }
}

class ReportExportService {
  static Future<Uint8List> buildPdfBytes({
    required String title,
    required String period,
    required String department,
    required String category,
    required List<ExpenseRecord> data,
  }) async {
    final header = await buildPdfLetterhead(title);
    double totalClaimed = 0;
    double totalPaid = 0;
    for (final d in data) {
      totalClaimed += ((d['amount'] ?? 0) as num).toDouble();
      totalPaid += ((d['paidAmount'] ?? 0) as num).toDouble();
    }
    final totalPending = (totalClaimed - totalPaid).clamp(0.0, double.infinity);

    final pdf = pw.Document();
    final rows = <List<String>>[];
    for (int i = 0; i < data.length; i++) {
      final d = data[i];
      final ts = d['createdAt'] as Timestamp?;
      final amt = ((d['amount'] ?? 0) as num).toDouble();
      final paid = ((d['paidAmount'] ?? 0) as num).toDouble();
      rows.add([
        '${i + 1}',
        formatDateTime(ts),
        (d['department'] ?? '').toString(),
        (d['category'] ?? '').toString(),
        (d['userName'] ?? '').toString(),
        (d['title'] ?? '').toString(),
        'Rs.${amt.toStringAsFixed(0)}',
        'Rs.${paid.toStringAsFixed(0)}',
        _formatStatusText((d['status'] ?? '').toString()),
      ]);
    }
    rows.add([
      '',
      '',
      '',
      '',
      '',
      'GRAND TOTAL (${data.length} Entries)',
      'Rs.${totalClaimed.toStringAsFixed(0)}',
      'Rs.${totalPaid.toStringAsFixed(0)}',
      'Bal: Rs.${totalPending.toStringAsFixed(0)}',
    ]);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        footer: (context) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'RPAM MANAGER • Generated ${DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now())}',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
            ),
            pw.Text(
              'Page ${context.pageNumber} of ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
            ),
          ],
        ),
        build: (context) => [
          header,
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#F1F8E9'),
              border: pw.Border.all(color: PdfColor.fromHex('#C5E1A5')),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Period: $period   |   Department: $department   |   Category: $category',
                  style: pw.TextStyle(
                      fontSize: 9, fontWeight: pw.FontWeight.bold),
                ),
                pw.Text(
                  'Entries: ${data.length}   |   Claimed: Rs.${totalClaimed.toStringAsFixed(0)}   |   Paid: Rs.${totalPaid.toStringAsFixed(0)}',
                  style: pw.TextStyle(
                      fontSize: 9,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColor.fromHex('#1B5E20')),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 8.5,
              color: PdfColors.white,
            ),
            headerDecoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#1B5E20'),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8),
            oddRowDecoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#F7FAF7'),
            ),
            border: pw.TableBorder.all(
              color: PdfColors.grey400,
              width: 0.5,
            ),
            cellAlignments: {
              0: pw.Alignment.center,
              6: pw.Alignment.centerRight,
              7: pw.Alignment.centerRight,
            },
            headers: [
              'Sr.',
              'Date & Time',
              'Department',
              'Category',
              'Employee',
              'Expense Title',
              'Claimed',
              'Paid',
              'Status',
            ],
            data: rows,
          ),
          pw.SizedBox(height: 28),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                children: [
                  pw.Container(width: 140, height: 0.8, color: PdfColors.black),
                  pw.SizedBox(height: 4),
                  pw.Text('Prepared By', style: const pw.TextStyle(fontSize: 9)),
                ],
              ),
              pw.Column(
                children: [
                  pw.Container(width: 140, height: 0.8, color: PdfColors.black),
                  pw.SizedBox(height: 4),
                  pw.Text('Verified By (Accountant)',
                      style: const pw.TextStyle(fontSize: 9)),
                ],
              ),
              pw.Column(
                children: [
                  pw.Container(width: 150, height: 0.8, color: PdfColors.black),
                  pw.SizedBox(height: 4),
                  pw.Text('Approved By (Principal / Admin)',
                      style: const pw.TextStyle(fontSize: 9)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    return pdf.save();
  }

  static Uint8List buildExcelBytes({
    required String title,
    required String period,
    required String department,
    required String category,
    required List<ExpenseRecord> data,
  }) {
    final excel = xl.Excel.createExcel();
    const sheetName = 'ExpenseReport';
    final sheet = excel[sheetName];
    excel.setDefaultSheet(sheetName);
    if (excel.tables.containsKey('Sheet1')) {
      excel.delete('Sheet1');
    }

    appendExcelLetterhead(sheet, title);
    sheet.appendRow([
      xl.TextCellValue(
          'Period: $period | Department: $department | Category: $category | Entries: ${data.length}')
    ]);
    sheet.appendRow([xl.TextCellValue('')]);

    final headerRowIndex = sheet.maxRows;
    sheet.appendRow([
      xl.TextCellValue('Sr. No.'),
      xl.TextCellValue('Date & Time'),
      xl.TextCellValue('Department'),
      xl.TextCellValue('Category'),
      xl.TextCellValue('Employee'),
      xl.TextCellValue('Bill No'),
      xl.TextCellValue('Expense Title'),
      xl.TextCellValue('Claimed Amount (Rs)'),
      xl.TextCellValue('Paid Amount (Rs)'),
      xl.TextCellValue('Payment Mode'),
      xl.TextCellValue('Status'),
    ]);

    final boldStyle = xl.CellStyle(bold: true);
    for (int c = 0; c < 11; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(
              columnIndex: c, rowIndex: headerRowIndex))
          .cellStyle = boldStyle;
    }

    double totalClaimed = 0;
    double totalPaid = 0;
    for (int i = 0; i < data.length; i++) {
      final d = data[i];
      final ts = d['createdAt'] as Timestamp?;
      final amt = ((d['amount'] ?? 0) as num).toDouble();
      final paid = ((d['paidAmount'] ?? 0) as num).toDouble();
      totalClaimed += amt;
      totalPaid += paid;
      sheet.appendRow([
        xl.IntCellValue(i + 1),
        xl.TextCellValue(formatDateTime(ts)),
        xl.TextCellValue((d['department'] ?? '').toString()),
        xl.TextCellValue((d['category'] ?? '').toString()),
        xl.TextCellValue((d['userName'] ?? '').toString()),
        xl.TextCellValue((d['billNo'] ?? '').toString()),
        xl.TextCellValue((d['title'] ?? '').toString()),
        xl.DoubleCellValue(amt),
        xl.DoubleCellValue(paid),
        xl.TextCellValue((d['paymentMode'] ?? '').toString()),
        xl.TextCellValue(_formatStatusText((d['status'] ?? '').toString())),
      ]);
    }

    final totalRowIndex = sheet.maxRows;
    sheet.appendRow([
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue('GRAND TOTAL'),
      xl.DoubleCellValue(totalClaimed),
      xl.DoubleCellValue(totalPaid),
      xl.TextCellValue(''),
      xl.TextCellValue(
          'Pending: Rs.${(totalClaimed - totalPaid).clamp(0.0, double.infinity).toStringAsFixed(0)}'),
    ]);
    for (int c = 6; c <= 10; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(
              columnIndex: c, rowIndex: totalRowIndex))
          .cellStyle = boldStyle;
    }

    final encoded = excel.encode();
    return Uint8List.fromList(encoded ?? <int>[]);
  }

  static Uint8List buildWordDocxBytes({
    required String title,
    required String period,
    required String department,
    required String category,
    required List<ExpenseRecord> data,
  }) {
    double totalClaimed = 0;
    double totalPaid = 0;
    for (final d in data) {
      totalClaimed += ((d['amount'] ?? 0) as num).toDouble();
      totalPaid += ((d['paidAmount'] ?? 0) as num).toDouble();
    }
    final totalPending = (totalClaimed - totalPaid).clamp(0.0, double.infinity);

    String para(
      String text, {
      bool bold = false,
      int sizeHalfPt = 20,
      String align = 'left',
      String colorHex = '000000',
      int spaceAfter = 60,
    }) {
      return '<w:p><w:pPr><w:jc w:val="$align"/><w:spacing w:after="$spaceAfter"/></w:pPr>'
          '<w:r><w:rPr>${bold ? '<w:b/>' : ''}<w:color w:val="$colorHex"/>'
          '<w:sz w:val="$sizeHalfPt"/><w:szCs w:val="$sizeHalfPt"/></w:rPr>'
          '<w:t xml:space="preserve">${_xmlEscape(text)}</w:t></w:r></w:p>';
    }

    String cell(
      String text, {
      bool bold = false,
      String? fillHex,
      String colorHex = '000000',
      String align = 'left',
      int sizeHalfPt = 17,
    }) {
      final shd = fillHex != null
          ? '<w:shd w:val="clear" w:color="auto" w:fill="$fillHex"/>'
          : '';
      return '<w:tc><w:tcPr>$shd<w:tcMar>'
          '<w:top w:w="70" w:type="dxa"/><w:bottom w:w="70" w:type="dxa"/>'
          '<w:left w:w="90" w:type="dxa"/><w:right w:w="90" w:type="dxa"/>'
          '</w:tcMar></w:tcPr>'
          '${para(text, bold: bold, sizeHalfPt: sizeHalfPt, align: align, colorHex: colorHex, spaceAfter: 0)}'
          '</w:tc>';
    }

    final tableRows = StringBuffer();
    tableRows.writeln('<w:tr>');
    for (final h in [
      'Sr.',
      'Date & Time',
      'Department',
      'Category',
      'Employee',
      'Expense Title',
      'Claimed',
      'Paid',
      'Status',
    ]) {
      tableRows.writeln(
        cell(h, bold: true, fillHex: '1B5E20', colorHex: 'FFFFFF', align: 'center'),
      );
    }
    tableRows.writeln('</w:tr>');

    for (int i = 0; i < data.length; i++) {
      final d = data[i];
      final ts = d['createdAt'] as Timestamp?;
      final amt = ((d['amount'] ?? 0) as num).toDouble();
      final paid = ((d['paidAmount'] ?? 0) as num).toDouble();
      final rowFill = i.isOdd ? 'F4F8F4' : null;
      tableRows.writeln('<w:tr>');
      tableRows.writeln(cell('${i + 1}', fillHex: rowFill, align: 'center'));
      tableRows.writeln(cell(formatDateTime(ts), fillHex: rowFill));
      tableRows
          .writeln(cell((d['department'] ?? '').toString(), fillHex: rowFill));
      tableRows
          .writeln(cell((d['category'] ?? '').toString(), fillHex: rowFill));
      tableRows
          .writeln(cell((d['userName'] ?? '').toString(), fillHex: rowFill));
      tableRows.writeln(cell((d['title'] ?? '').toString(), fillHex: rowFill));
      tableRows.writeln(cell('Rs.${amt.toStringAsFixed(0)}',
          fillHex: rowFill, align: 'right'));
      tableRows.writeln(cell('Rs.${paid.toStringAsFixed(0)}',
          fillHex: rowFill, align: 'right'));
      tableRows.writeln(cell(
          _formatStatusText((d['status'] ?? '').toString()),
          fillHex: rowFill));
      tableRows.writeln('</w:tr>');
    }

    tableRows.writeln('<w:tr>');
    tableRows.writeln(cell('', fillHex: 'E8F5E9'));
    tableRows.writeln(cell('', fillHex: 'E8F5E9'));
    tableRows.writeln(cell('', fillHex: 'E8F5E9'));
    tableRows.writeln(cell('', fillHex: 'E8F5E9'));
    tableRows.writeln(cell('', fillHex: 'E8F5E9'));
    tableRows.writeln(cell('GRAND TOTAL (${data.length} Entries)',
        bold: true, fillHex: 'E8F5E9'));
    tableRows.writeln(cell('Rs.${totalClaimed.toStringAsFixed(0)}',
        bold: true, fillHex: 'E8F5E9', align: 'right'));
    tableRows.writeln(cell('Rs.${totalPaid.toStringAsFixed(0)}',
        bold: true, fillHex: 'E8F5E9', align: 'right'));
    tableRows.writeln(cell('Bal: Rs.${totalPending.toStringAsFixed(0)}',
        bold: true, fillHex: 'E8F5E9'));
    tableRows.writeln('</w:tr>');

    final org = OrganizationSession.currentOrgData;
    final orgTrust = (org['trustName'] ?? '').toString().trim();
    final orgName = (org['name'] ?? 'RPAM MANAGER').toString().trim();
    final orgContactLine = [
      (org['address'] ?? '').toString().trim(),
      (org['contact'] ?? '').toString().trim(),
      (org['email'] ?? '').toString().trim(),
    ].where((s) => s.isNotEmpty).join(' | ');
    final orgAff = (org['affiliation'] ?? '').toString().trim();

    final documentXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    ${orgTrust.isNotEmpty ? para(orgTrust, sizeHalfPt: 20, align: 'center', spaceAfter: 40) : ''}
    ${para(orgName.toUpperCase(), bold: true, sizeHalfPt: 28, align: 'center', colorHex: '8B0000', spaceAfter: 40)}
    ${orgContactLine.isNotEmpty ? para(orgContactLine, sizeHalfPt: 16, align: 'center', colorHex: '444444', spaceAfter: 40) : ''}
    ${orgAff.isNotEmpty ? para(orgAff, sizeHalfPt: 16, align: 'center', colorHex: '444444', spaceAfter: 100) : ''}
    ${para(title, bold: true, sizeHalfPt: 24, align: 'center', colorHex: '1B5E20', spaceAfter: 80)}
    ${para('Date: ${DateFormat('dd/MM/yyyy').format(DateTime.now())}   |   Period: $period   |   Department: $department   |   Category: $category', bold: true, sizeHalfPt: 18, align: 'center', spaceAfter: 60)}
    ${para('Entries: ${data.length}   |   Total Claimed: Rs.${totalClaimed.toStringAsFixed(0)}   |   Total Paid: Rs.${totalPaid.toStringAsFixed(0)}   |   Pending: Rs.${totalPending.toStringAsFixed(0)}', bold: true, sizeHalfPt: 18, align: 'center', colorHex: '1B5E20', spaceAfter: 140)}
    <w:tbl>
      <w:tblPr>
        <w:tblW w:w="15400" w:type="dxa"/>
        <w:tblBorders>
          <w:top w:val="single" w:sz="6" w:space="0" w:color="999999"/>
          <w:left w:val="single" w:sz="6" w:space="0" w:color="999999"/>
          <w:bottom w:val="single" w:sz="6" w:space="0" w:color="999999"/>
          <w:right w:val="single" w:sz="6" w:space="0" w:color="999999"/>
          <w:insideH w:val="single" w:sz="4" w:space="0" w:color="CCCCCC"/>
          <w:insideV w:val="single" w:sz="4" w:space="0" w:color="CCCCCC"/>
        </w:tblBorders>
      </w:tblPr>
      $tableRows
    </w:tbl>
    ${para('', spaceAfter: 360)}
    ${para('Prepared By: ___________________          Verified By (Accountant): ___________________          Approved By (Principal / Admin): ___________________', sizeHalfPt: 18, align: 'center', spaceAfter: 40)}
    <w:sectPr>
      <w:pgSz w:w="16838" w:h="11906" w:orient="landscape"/>
      <w:pgMar w:top="720" w:right="720" w:bottom="720" w:left="720"/>
    </w:sectPr>
  </w:body>
</w:document>''';

    const contentTypesXml =
        '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>''';

    const relsXml = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''';

    final archive = Archive();
    void addXml(String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    addXml('[Content_Types].xml', contentTypesXml);
    addXml('_rels/.rels', relsXml);
    addXml('word/document.xml', documentXml);

    final zipped = ZipEncoder().encode(archive);
    return Uint8List.fromList(zipped ?? <int>[]);
  }

  static Future<File> saveFile({
    required Uint8List bytes,
    required String fileName,
  }) async {
    Directory? targetDir;
    try {
      targetDir = await getDownloadsDirectory();
    } catch (_) {}
    if (targetDir == null) {
      try {
        targetDir = await getExternalStorageDirectory();
      } catch (_) {}
    }
    targetDir ??= await getApplicationDocumentsDirectory();

    final reportsDir = Directory('${targetDir.path}/RPAM_Reports');
    if (!await reportsDir.exists()) {
      await reportsDir.create(recursive: true);
    }
    final file = File('${reportsDir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }
}

// ==================== REPORT PREVIEW SCREEN (PRINT / DOWNLOAD / SHARE / VIEW) ====================
class ReportPreviewScreen extends StatefulWidget {
  final String title;
  final String period;
  final String department;
  final String category;
  final List<ExpenseRecord> data;
  final ReportFormat initialFormat;

  const ReportPreviewScreen({
    super.key,
    required this.title,
    required this.period,
    required this.department,
    required this.category,
    required this.data,
    this.initialFormat = ReportFormat.pdf,
  });

  @override
  State<ReportPreviewScreen> createState() => _ReportPreviewScreenState();
}

class _ReportPreviewScreenState extends State<ReportPreviewScreen> {
  late ReportFormat _format;
  bool _busy = false;
  Uint8List? _cachedPdfBytes;

  @override
  void initState() {
    super.initState();
    _format = widget.initialFormat;
  }

  String _fileNameFor(ReportFormat fmt) {
    final ext = fmt == ReportFormat.pdf
        ? 'pdf'
        : fmt == ReportFormat.excel
            ? 'xlsx'
            : 'docx';
    return 'RPAM_${_sanitizeFilePart(widget.period)}_${_sanitizeFilePart(widget.department)}_${_sanitizeFilePart(widget.category)}_Report.$ext';
  }

  Future<Uint8List> _getPdfBytes() async {
    _cachedPdfBytes ??= await ReportExportService.buildPdfBytes(
      title: widget.title,
      period: widget.period,
      department: widget.department,
      category: widget.category,
      data: widget.data,
    );
    return _cachedPdfBytes!;
  }

  Future<Uint8List> _getBytesFor(ReportFormat fmt) async {
    switch (fmt) {
      case ReportFormat.pdf:
        return _getPdfBytes();
      case ReportFormat.excel:
        return ReportExportService.buildExcelBytes(
          title: widget.title,
          period: widget.period,
          department: widget.department,
          category: widget.category,
          data: widget.data,
        );
      case ReportFormat.word:
        return ReportExportService.buildWordDocxBytes(
          title: widget.title,
          period: widget.period,
          department: widget.department,
          category: widget.category,
          data: widget.data,
        );
    }
  }

  Future<void> _printDirect() async {
    setState(() => _busy = true);
    try {
      final bytes = await _getPdfBytes();
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: _fileNameFor(ReportFormat.pdf),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Print error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _downloadCurrent() async {
    setState(() => _busy = true);
    try {
      final bytes = await _getBytesFor(_format);
      final file = await ReportExportService.saveFile(
        bytes: bytes,
        fileName: _fileNameFor(_format),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Report downloaded: ${file.path}'),
            backgroundColor: Colors.green,
            action: SnackBarAction(
              label: 'VIEW',
              textColor: Colors.white,
              onPressed: () => OpenFilex.open(file.path),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Download error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareCurrent() async {
    setState(() => _busy = true);
    try {
      final bytes = await _getBytesFor(_format);
      final file = await ReportExportService.saveFile(
        bytes: bytes,
        fileName: _fileNameFor(_format),
      );
      await Share.shareXFiles(
        [XFile(file.path)],
        text: '${widget.title} (${_format.name.toUpperCase()})',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Share error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _viewExternal() async {
    setState(() => _busy = true);
    try {
      final bytes = await _getBytesFor(_format);
      final file = await ReportExportService.saveFile(
        bytes: bytes,
        fileName: _fileNameFor(_format),
      );
      final result = await OpenFilex.open(file.path);
      if (result.type != ResultType.done && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No external app found to open ${_format.name.toUpperCase()} (${result.message}). You can use Preview or Share.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('View error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _buildStructuredTablePreview() {
    double totalClaimed = 0;
    double totalPaid = 0;
    for (final d in widget.data) {
      totalClaimed += ((d['amount'] ?? 0) as num).toDouble();
      totalPaid += ((d['paidAmount'] ?? 0) as num).toDouble();
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Card(
        elevation: 2,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if ((OrganizationSession.currentOrgData['trustName'] ?? '')
                  .toString()
                  .trim()
                  .isNotEmpty)
                Text(
                  OrganizationSession.currentOrgData['trustName'].toString(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11, color: Colors.black54),
                ),
              Text(
                OrganizationSession.orgName.toUpperCase(),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF8B0000),
                ),
              ),
              if ((OrganizationSession.currentOrgData['address'] ?? '')
                  .toString()
                  .trim()
                  .isNotEmpty)
                Text(
                  OrganizationSession.currentOrgData['address'].toString(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 10, color: Colors.black54),
                ),
              const Divider(height: 18),
              Text(
                '${widget.title} (${_format == ReportFormat.excel ? 'Excel .xlsx' : 'Word .docx'} Preview)',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Color(0xFF1B5E20),
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F8E9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Period: ${widget.period}  |  Dept: ${widget.department}  |  Category: ${widget.category}\n'
                  'Entries: ${widget.data.length}  |  Claimed: Rs.${totalClaimed.toStringAsFixed(0)}  |  Paid: Rs.${totalPaid.toStringAsFixed(0)}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowColor: WidgetStateProperty.all(
                      const Color(0xFF1B5E20)),
                  headingTextStyle: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                  dataRowMinHeight: 36,
                  dataRowMaxHeight: 48,
                  columnSpacing: 16,
                  border: TableBorder.all(color: Colors.grey.shade300),
                  columns: const [
                    DataColumn(label: Text('Sr.')),
                    DataColumn(label: Text('Date & Time')),
                    DataColumn(label: Text('Department')),
                    DataColumn(label: Text('Category')),
                    DataColumn(label: Text('Employee')),
                    DataColumn(label: Text('Title')),
                    DataColumn(label: Text('Claimed'), numeric: true),
                    DataColumn(label: Text('Paid'), numeric: true),
                    DataColumn(label: Text('Status')),
                  ],
                  rows: [
                    ...List.generate(widget.data.length, (i) {
                      final d = widget.data[i];
                      final ts = d['createdAt'] as Timestamp?;
                      final amt = ((d['amount'] ?? 0) as num).toDouble();
                      final paid = ((d['paidAmount'] ?? 0) as num).toDouble();
                      return DataRow(
                        color: WidgetStateProperty.all(
                          i.isOdd ? const Color(0xFFF7FAF7) : Colors.white,
                        ),
                        cells: [
                          DataCell(Text('${i + 1}')),
                          DataCell(Text(formatDateTime(ts))),
                          DataCell(Text((d['department'] ?? '').toString())),
                          DataCell(Text((d['category'] ?? '').toString())),
                          DataCell(Text((d['userName'] ?? '').toString())),
                          DataCell(Text((d['title'] ?? '').toString())),
                          DataCell(Text('Rs.${amt.toStringAsFixed(0)}')),
                          DataCell(Text('Rs.${paid.toStringAsFixed(0)}')),
                          DataCell(Text(_formatStatusText(
                              (d['status'] ?? '').toString()))),
                        ],
                      );
                    }),
                    DataRow(
                      color: WidgetStateProperty.all(const Color(0xFFE8F5E9)),
                      cells: [
                        const DataCell(Text('')),
                        const DataCell(Text('')),
                        const DataCell(Text('')),
                        const DataCell(Text('')),
                        const DataCell(Text('')),
                        const DataCell(Text('GRAND TOTAL',
                            style: TextStyle(fontWeight: FontWeight.bold))),
                        DataCell(Text('Rs.${totalClaimed.toStringAsFixed(0)}',
                            style:
                                const TextStyle(fontWeight: FontWeight.bold))),
                        DataCell(Text('Rs.${totalPaid.toStringAsFixed(0)}',
                            style:
                                const TextStyle(fontWeight: FontWeight.bold))),
                        DataCell(Text('${widget.data.length} Entries',
                            style:
                                const TextStyle(fontWeight: FontWeight.bold))),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Report Preview'),
        actions: [
          IconButton(
            icon: const Icon(Icons.print),
            tooltip: 'Direct Print',
            onPressed: _busy ? null : _printDirect,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                const Text('Format:',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(width: 8),
                Expanded(
                  child: SegmentedButton<ReportFormat>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: ReportFormat.pdf,
                        label: Text('PDF'),
                        icon: Icon(Icons.picture_as_pdf, size: 16),
                      ),
                      ButtonSegment(
                        value: ReportFormat.excel,
                        label: Text('Excel'),
                        icon: Icon(Icons.table_chart, size: 16),
                      ),
                      ButtonSegment(
                        value: ReportFormat.word,
                        label: Text('Word'),
                        icon: Icon(Icons.description, size: 16),
                      ),
                    ],
                    selected: {_format},
                    onSelectionChanged: (s) =>
                        setState(() => _format = s.first),
                  ),
                ),
              ],
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: _format == ReportFormat.pdf
                ? PdfPreview(
                    build: (_) => _getPdfBytes(),
                    useActions: false,
                    canChangeOrientation: false,
                    canChangePageFormat: false,
                    canDebug: false,
                    pdfFileName: _fileNameFor(ReportFormat.pdf),
                  )
                : _buildStructuredTablePreview(),
          ),
          SafeArea(
            top: false,
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: _busy ? null : _printDirect,
                      icon: const Icon(Icons.print, size: 16),
                      label: const Text('Print',
                          style: TextStyle(fontSize: 12),
                          overflow: TextOverflow.ellipsis),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: _busy ? null : _downloadCurrent,
                      icon: const Icon(Icons.download, size: 16),
                      label: const Text('Save',
                          style: TextStyle(fontSize: 12),
                          overflow: TextOverflow.ellipsis),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: _busy ? null : _shareCurrent,
                      icon: const Icon(Icons.share, size: 16),
                      label: const Text('Share',
                          style: TextStyle(fontSize: 12),
                          overflow: TextOverflow.ellipsis),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: _busy ? null : _viewExternal,
                      icon: const Icon(Icons.open_in_new, size: 16),
                      label: const Text('View',
                          style: TextStyle(fontSize: 12),
                          overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------- TAB 5: REUSABLE REPORTS TAB (DAILY/WEEKLY/MONTHLY/YEARLY + DEPT + CATEGORY + PDF/EXCEL/WORD + PRINT/PREVIEW) ----------
class AdminReportsTab extends StatefulWidget {
  final String reportPrefix;
  final bool isAdmin;
  const AdminReportsTab({
    super.key,
    this.reportPrefix = 'Admin',
    this.isAdmin = false,
  });

  @override
  State<AdminReportsTab> createState() => _AdminReportsTabState();
}

class _AdminReportsTabState extends State<AdminReportsTab> {
  String _filterType = 'Monthly';
  String _selectedDept = 'All';
  String _selectedCategory = 'All';
  DateTime _fromDate = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _toDate = DateTime.now();
  ReportFormat _selectedFormat = ReportFormat.pdf;
  bool _processing = false;

  String get _periodLabel {
    if (_filterType == 'Custom') {
      final fmt = DateFormat('dd MMM yyyy');
      return '${fmt.format(_fromDate)} to ${fmt.format(_toDate)}';
    }
    return _filterType;
  }

  Future<void> _pickDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDateRange: DateTimeRange(start: _fromDate, end: _toDate),
    );
    if (picked != null && mounted) {
      setState(() {
        _fromDate = picked.start;
        _toDate = picked.end;
      });
    }
  }

  Future<void> _pickSingleDate({required bool isFrom}) async {
    final initial = isFrom ? _fromDate : _toDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null && mounted) {
      setState(() {
        if (isFrom) {
          _fromDate = picked;
          if (_fromDate.isAfter(_toDate)) _toDate = _fromDate;
        } else {
          _toDate = picked;
          if (_toDate.isBefore(_fromDate)) _fromDate = _toDate;
        }
      });
    }
  }

  List<QueryDocumentSnapshot> _filterDocSnapshots(
      List<QueryDocumentSnapshot> docs) {
    final now = DateTime.now();
    final sevenDaysAgo = now.subtract(const Duration(days: 7));
    final startBoundary =
        DateTime(_fromDate.year, _fromDate.month, _fromDate.day, 0, 0, 0);
    final endBoundary =
        DateTime(_toDate.year, _toDate.month, _toDate.day, 23, 59, 59, 999);

    return docs.where((doc) {
      final d = doc.data() as ExpenseRecord;
      if (!docMatchesOrg(d, OrganizationSession.currentOrgId)) {
        return false;
      }
      if (_selectedDept != 'All' && d['department'] != _selectedDept) {
        return false;
      }
      if (_selectedCategory != 'All' && d['category'] != _selectedCategory) {
        return false;
      }
      final ts = d['createdAt'] as Timestamp?;
      if (ts == null) return true;
      final dt = ts.toDate();

      if (_filterType == 'Daily') {
        return dt.year == now.year &&
            dt.month == now.month &&
            dt.day == now.day;
      } else if (_filterType == 'Weekly') {
        return dt.isAfter(sevenDaysAgo);
      } else if (_filterType == 'Monthly') {
        return dt.year == now.year && dt.month == now.month;
      } else if (_filterType == 'Yearly') {
        return dt.year == now.year;
      } else if (_filterType == 'Custom') {
        return !dt.isBefore(startBoundary) && !dt.isAfter(endBoundary);
      }
      return true;
    }).toList();
  }

  String _reportTitle() {
    return '${widget.reportPrefix} - $_periodLabel Expense Report (Dept: $_selectedDept | Category: $_selectedCategory)';
  }

  String _fileNameFor(ReportFormat fmt) {
    final ext = fmt == ReportFormat.pdf
        ? 'pdf'
        : fmt == ReportFormat.excel
            ? 'xlsx'
            : 'docx';
    return 'RPAM_${_sanitizeFilePart(_periodLabel)}_${_sanitizeFilePart(_selectedDept)}_${_sanitizeFilePart(_selectedCategory)}_Report.$ext';
  }

  Future<Uint8List> _buildBytes(
      ReportFormat fmt, List<ExpenseRecord> data) async {
    final title = _reportTitle();
    switch (fmt) {
      case ReportFormat.pdf:
        return ReportExportService.buildPdfBytes(
          title: title,
          period: _periodLabel,
          department: _selectedDept,
          category: _selectedCategory,
          data: data,
        );
      case ReportFormat.excel:
        return ReportExportService.buildExcelBytes(
          title: title,
          period: _periodLabel,
          department: _selectedDept,
          category: _selectedCategory,
          data: data,
        );
      case ReportFormat.word:
        return ReportExportService.buildWordDocxBytes(
          title: title,
          period: _periodLabel,
          department: _selectedDept,
          category: _selectedCategory,
          data: data,
        );
    }
  }

  void _openPreview(List<ExpenseRecord> data, {ReportFormat? format}) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReportPreviewScreen(
          title: _reportTitle(),
          period: _periodLabel,
          department: _selectedDept,
          category: _selectedCategory,
          data: data,
          initialFormat: format ?? _selectedFormat,
        ),
      ),
    );
  }

  Future<void> _directPrint(List<ExpenseRecord> data) async {
    setState(() => _processing = true);
    try {
      final bytes = await _buildBytes(ReportFormat.pdf, data);
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: _fileNameFor(ReportFormat.pdf),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Print error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _downloadReport(List<ExpenseRecord> data) async {
    setState(() => _processing = true);
    try {
      final bytes = await _buildBytes(_selectedFormat, data);
      final file = await ReportExportService.saveFile(
        bytes: bytes,
        fileName: _fileNameFor(_selectedFormat),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Downloaded: ${file.path}'),
            backgroundColor: Colors.green,
            action: SnackBarAction(
              label: 'VIEW',
              textColor: Colors.white,
              onPressed: () => OpenFilex.open(file.path),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Download error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _shareReport(List<ExpenseRecord> data) async {
    setState(() => _processing = true);
    try {
      final bytes = await _buildBytes(_selectedFormat, data);
      final file = await ReportExportService.saveFile(
        bytes: bytes,
        fileName: _fileNameFor(_selectedFormat),
      );
      await Share.shareXFiles(
        [XFile(file.path)],
        text: '${_reportTitle()} (${_selectedFormat.name.toUpperCase()})',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Share error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _viewReport(List<ExpenseRecord> data) async {
    if (_selectedFormat == ReportFormat.pdf) {
      _openPreview(data, format: ReportFormat.pdf);
      return;
    }
    setState(() => _processing = true);
    try {
      final bytes = await _buildBytes(_selectedFormat, data);
      final file = await ReportExportService.saveFile(
        bytes: bytes,
        fileName: _fileNameFor(_selectedFormat),
      );
      final res = await OpenFilex.open(file.path);
      if (res.type != ResultType.done && mounted) {
        _openPreview(data, format: _selectedFormat);
      }
    } catch (_) {
      if (mounted) _openPreview(data, format: _selectedFormat);
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('expenses')
          .orderBy('createdAt', descending: true)
          .snapshots(),
      builder: (context, expSnap) {
        final List<QueryDocumentSnapshot> filteredDocs = expSnap.hasData
            ? _filterDocSnapshots(expSnap.data!.docs)
            : <QueryDocumentSnapshot>[];
        final List<ExpenseRecord> filteredData =
            filteredDocs.map((e) => e.data() as ExpenseRecord).toList();
        double totalClaimed = 0;
        double totalPaid = 0;
        for (final d in filteredData) {
          totalClaimed += ((d['amount'] ?? 0) as num).toDouble();
          totalPaid += ((d['paidAmount'] ?? 0) as num).toDouble();
        }
        final totalPending =
            (totalClaimed - totalPaid).clamp(0.0, double.infinity);

        return Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Card(
                elevation: 1,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              value: _filterType,
                              isDense: true,
                              decoration: const InputDecoration(
                                labelText: 'Report Period',
                                border: OutlineInputBorder(),
                              ),
                              items: const [
                                DropdownMenuItem(
                                    value: 'Daily',
                                    child: Text('Daily (Today)')),
                                DropdownMenuItem(
                                    value: 'Weekly',
                                    child: Text('Weekly (7 Days)')),
                                DropdownMenuItem(
                                    value: 'Monthly',
                                    child: Text('Monthly (This Month)')),
                                DropdownMenuItem(
                                    value: 'Yearly',
                                    child: Text('Yearly (This Year)')),
                                DropdownMenuItem(
                                    value: 'Custom',
                                    child: Text('Date Range')),
                                DropdownMenuItem(
                                    value: 'All', child: Text('All Time')),
                              ],
                              onChanged: (v) {
                                final next = v ?? 'Monthly';
                                setState(() => _filterType = next);
                                if (next == 'Custom') {
                                  _pickDateRange();
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: StreamBuilder<QuerySnapshot>(
                              stream: FirebaseFirestore.instance
                                  .collection('departments')
                                  .orderBy('name')
                                  .snapshots(),
                              builder: (context, snap) {
                                final List<String> depts = <String>[
                                  'All',
                                  ...(snap.data?.docs
                                          .where((doc) => docMatchesOrg(
                                              doc.data() as ExpenseRecord,
                                              OrganizationSession.currentOrgId))
                                          .map((d) => d['name'].toString())
                                          .toList() ??
                                      <String>[]),
                                ];
                                return DropdownButtonFormField<String>(
                                  value: depts.contains(_selectedDept)
                                      ? _selectedDept
                                      : 'All',
                                  isDense: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Department',
                                    border: OutlineInputBorder(),
                                  ),
                                  items: depts
                                      .map((d) => DropdownMenuItem<String>(
                                          value: d,
                                          child: Text(d,
                                              overflow: TextOverflow.ellipsis)))
                                      .toList(),
                                  onChanged: (v) => setState(
                                      () => _selectedDept = v ?? 'All'),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                      if (_filterType == 'Custom') ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 10),
                                ),
                                onPressed: () =>
                                    _pickSingleDate(isFrom: true),
                                icon: const Icon(Icons.date_range, size: 16),
                                label: Text(
                                  'From: ${DateFormat('dd MMM yy').format(_fromDate)}',
                                  style: const TextStyle(fontSize: 12),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 10),
                                ),
                                onPressed: () =>
                                    _pickSingleDate(isFrom: false),
                                icon: const Icon(Icons.event, size: 16),
                                label: Text(
                                  'To: ${DateFormat('dd MMM yy').format(_toDate)}',
                                  style: const TextStyle(fontSize: 12),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton.filledTonal(
                              icon: const Icon(Icons.calendar_month, size: 18),
                              tooltip: 'Select Date Range',
                              onPressed: _pickDateRange,
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 8),
                      StreamBuilder<QuerySnapshot>(
                        stream: FirebaseFirestore.instance
                            .collection('categories')
                            .orderBy('name')
                            .snapshots(),
                        builder: (context, catSnap) {
                          final List<String> cats = <String>[
                            'All',
                            ...mergeCategories(catSnap.data),
                          ];
                          return DropdownButtonFormField<String>(
                            value: cats.contains(_selectedCategory)
                                ? _selectedCategory
                                : 'All',
                            isDense: true,
                            decoration: const InputDecoration(
                              labelText: 'Category',
                              prefixIcon: Icon(Icons.category_outlined,
                                  size: 18),
                              border: OutlineInputBorder(),
                            ),
                            items: cats
                                .map((c) => DropdownMenuItem<String>(
                                    value: c, child: Text(c)))
                                .toList(),
                            onChanged: (v) => setState(
                                () => _selectedCategory = v ?? 'All'),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Card(
                color: const Color(0xFFE8F5E9),
                elevation: 0,
                child: ListTile(
                  dense: true,
                  title: Text(
                    '$_periodLabel • $_selectedDept • $_selectedCategory (${filteredData.length} Entries)',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 12.5),
                  ),
                  subtitle: Text(
                    'Claimed: Rs.${totalClaimed.toStringAsFixed(0)}  |  Paid: Rs.${totalPaid.toStringAsFixed(0)}  |  Pending: Rs.${totalPending.toStringAsFixed(0)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.print, color: Color(0xFF1B5E20)),
                    tooltip: 'Direct Print Report',
                    onPressed: (filteredData.isEmpty || _processing)
                        ? null
                        : () => _directPrint(filteredData),
                  ),
                ),
              ),
              if (_processing) const LinearProgressIndicator(),
              Expanded(
                child: !expSnap.hasData
                    ? const Center(child: CircularProgressIndicator())
                    : filteredData.isEmpty
                        ? const Center(
                            child: Text(
                                'No expense records found for the selected filters.'),
                          )
                        : ListView.builder(
                            itemCount: filteredDocs.length,
                            itemBuilder: (context, i) {
                              final doc = filteredDocs[i];
                              final d = filteredData[i];
                              final ts = d['createdAt'] as Timestamp?;
                              final receiptUrl =
                                  (d['receiptUrl'] ?? '').toString().trim();
                              return Card(
                                margin: const EdgeInsets.symmetric(vertical: 3),
                                child: ListTile(
                                  dense: true,
                                  title: Text(
                                    '${d['title']} (${d['department']}) - Rs.${d['amount']}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600),
                                  ),
                                  subtitle: Text(
                                    '${d['userName']} • ${d['category'] ?? ''} • ${formatDateTime(ts)} • ${_formatStatusText((d['status'] ?? '').toString())}',
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                  trailing: receiptUrl.isNotEmpty
                                      ? Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              icon: const Icon(Icons.receipt,
                                                  size: 20),
                                              tooltip: 'View Receipt',
                                              onPressed: () =>
                                                  showReceiptDialog(
                                                context,
                                                receiptUrl,
                                                (d['title'] ?? '').toString(),
                                                expenseRef: doc.reference,
                                                canDelete: widget.isAdmin,
                                              ),
                                            ),
                                            if (widget.isAdmin)
                                              IconButton(
                                                icon: const Icon(
                                                    Icons.delete_outline,
                                                    size: 20,
                                                    color: Colors.red),
                                                tooltip: 'Delete Receipt',
                                                onPressed: () =>
                                                    confirmAndDeleteReceipt(
                                                  context,
                                                  doc.reference,
                                                  (d['title'] ?? '').toString(),
                                                ),
                                              ),
                                          ],
                                        )
                                      : const Tooltip(
                                          message: 'Receipt Deleted',
                                          child: Icon(
                                            Icons.no_photography_outlined,
                                            size: 18,
                                            color: Colors.grey,
                                          ),
                                        ),
                                ),
                              );
                            },
                          ),
              ),
              const SizedBox(height: 6),
              Card(
                elevation: 2,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SegmentedButton<ReportFormat>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: ReportFormat.pdf,
                            label: Text('PDF'),
                            icon: Icon(Icons.picture_as_pdf, size: 16),
                          ),
                          ButtonSegment(
                            value: ReportFormat.excel,
                            label: Text('Excel'),
                            icon: Icon(Icons.table_chart, size: 16),
                          ),
                          ButtonSegment(
                            value: ReportFormat.word,
                            label: Text('Word'),
                            icon: Icon(Icons.description, size: 16),
                          ),
                        ],
                        selected: {_selectedFormat},
                        onSelectionChanged: (s) =>
                            setState(() => _selectedFormat = s.first),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: (filteredData.isEmpty || _processing)
                                  ? null
                                  : () => _openPreview(filteredData),
                              icon: const Icon(Icons.preview, size: 17),
                              label: const Text('Preview'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: (filteredData.isEmpty || _processing)
                                  ? null
                                  : () => _directPrint(filteredData),
                              icon: const Icon(Icons.print, size: 17),
                              label: const Text('Print'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: (filteredData.isEmpty || _processing)
                                  ? null
                                  : () => _downloadReport(filteredData),
                              icon: const Icon(Icons.download, size: 16),
                              label: const Text('Download'),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: (filteredData.isEmpty || _processing)
                                  ? null
                                  : () => _shareReport(filteredData),
                              icon: const Icon(Icons.share, size: 16),
                              label: const Text('Share'),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: (filteredData.isEmpty || _processing)
                                  ? null
                                  : () => _viewReport(filteredData),
                              icon: const Icon(Icons.visibility, size: 16),
                              label: const Text('View'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ==================== ACCOUNTANT SCREEN (4 TABS WITH ONE-TOUCH DASHBOARD) ====================
class AccountantHomeScreen extends StatefulWidget {
  final ExpenseRecord userData;
  final String? orgId;
  final Map<String, dynamic>? orgData;
  const AccountantHomeScreen({
    super.key,
    required this.userData,
    this.orgId,
    this.orgData,
  });

  @override
  State<AccountantHomeScreen> createState() => _AccountantHomeScreenState();
}

class _AccountantHomeScreenState extends State<AccountantHomeScreen> {
  int _tabIndex = 0;

  void _navigateToTab(int index) {
    if (index >= 0 && index < 4) {
      setState(() => _tabIndex = index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final photoUrl = (widget.userData['photoUrl'] ?? '').toString();
    final userName = (widget.userData['name'] ?? 'Accounts').toString();
    final dept = (widget.userData['department'] ?? 'Accounts').toString();
    final orgShort =
        (widget.orgData?['shortName'] ?? OrganizationSession.shortName)
            .toString();

    final pages = [
      AccountantDashboardAndBillsTab(onNavigateToTab: _navigateToTab),
      const AdminDepartmentWiseViewTab(),
      PersonalExpenseSection(
        userData: widget.userData,
        dashboardHeading: 'Accountant Personal Expense Summary',
      ),
      const AdminReportsTab(reportPrefix: 'Accounts'),
    ];

    const tabTitles = [
      'Accounts Dashboard',
      'Department Requests',
      'My Expenses',
      'Reports & Print',
    ];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0.5,
        titleSpacing: 12,
        title: Row(
          children: [
            buildUserAvatar(
              photoUrl: photoUrl,
              fallbackName: userName,
              bgColor: getDepartmentColor(dept),
              radius: 17,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tabTitles[_tabIndex],
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    '$orgShort Accounts • $userName',
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(fontSize: 11, color: Colors.black54),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (_tabIndex != 0)
            IconButton(
              icon: const Icon(Icons.dashboard_outlined),
              tooltip: 'Back to Dashboard',
              onPressed: () => _navigateToTab(0),
            ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: () => FirebaseAuth.instance.signOut(),
          ),
        ],
      ),
      body: pages[_tabIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        backgroundColor: Colors.white,
        onDestinationSelected: _navigateToTab,
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard),
              label: 'Dashboard'),
          NavigationDestination(
              icon: Icon(Icons.folder_shared_outlined),
              selectedIcon: Icon(Icons.folder_shared),
              label: 'Dept View'),
          NavigationDestination(
              icon: Icon(Icons.add_card_outlined),
              selectedIcon: Icon(Icons.add_card),
              label: 'My Expense'),
          NavigationDestination(
              icon: Icon(Icons.analytics_outlined),
              selectedIcon: Icon(Icons.analytics),
              label: 'Reports'),
        ],
      ),
    );
  }
}

class AccountantDashboardAndBillsTab extends StatefulWidget {
  final ValueChanged<int> onNavigateToTab;
  const AccountantDashboardAndBillsTab({
    super.key,
    required this.onNavigateToTab,
  });

  @override
  State<AccountantDashboardAndBillsTab> createState() =>
      _AccountantDashboardAndBillsTabState();
}

class _AccountantDashboardAndBillsTabState
    extends State<AccountantDashboardAndBillsTab>
    with SingleTickerProviderStateMixin {
  late final TabController _accTabCtrl;
  String _filterStatus = 'All';
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _accTabCtrl = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _accTabCtrl.dispose();
    super.dispose();
  }

  void _showPaymentDialog(BuildContext context, DocumentSnapshot doc) {
    final d = doc.data() as ExpenseRecord;
    final claimedAmt = ((d['amount'] ?? 0) as num).toDouble();
    final paidCtrl = TextEditingController(text: claimedAmt.toStringAsFixed(0));
    final txnCtrl = TextEditingController();
    String mode = 'UPI / Bank Transfer';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Disburse Payment • ${d['userName']}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bill: ${d['title']} • Claimed: Rs.${claimedAmt.toStringAsFixed(0)}',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: paidCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Paid Amount (Rs)',
                    prefixIcon: Icon(Icons.currency_rupee),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: mode,
                  decoration: const InputDecoration(
                    labelText: 'Payment Mode',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: 'UPI / Bank Transfer',
                        child: Text('UPI / Bank Transfer')),
                    DropdownMenuItem(
                        value: 'NEFT / RTGS', child: Text('NEFT / RTGS')),
                    DropdownMenuItem(value: 'Cash', child: Text('Cash')),
                    DropdownMenuItem(value: 'Cheque', child: Text('Cheque')),
                  ],
                  onChanged: (v) => setDialogState(
                    () => mode = v ?? 'UPI / Bank Transfer',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: txnCtrl,
                  decoration: const InputDecoration(
                    labelText: 'UTR / Cheque / Voucher Reference',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.check, size: 17),
              onPressed: () async {
                final parsedPaid = double.tryParse(paidCtrl.text.trim());
                if (parsedPaid == null || parsedPaid <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                          'Please enter a valid payment amount greater than 0.'),
                      backgroundColor: Colors.red,
                    ),
                  );
                  return;
                }
                final currentUser = FirebaseAuth.instance.currentUser;
                await doc.reference.update({
                  'status': 'paid',
                  'paidAmount': parsedPaid,
                  'paymentMode': txnCtrl.text.trim().isEmpty
                      ? mode
                      : '$mode (${txnCtrl.text.trim()})',
                  'paidAt': FieldValue.serverTimestamp(),
                  'paidBy':
                      currentUser?.email ?? currentUser?.uid ?? 'accountant',
                });
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                          'Payment of Rs.${parsedPaid.toStringAsFixed(0)} recorded successfully.'),
                      backgroundColor: Colors.green,
                    ),
                  );
                }
              },
              label: const Text('Confirm Payment'),
            ),
          ],
        ),
      ),
    ).then((_) {
      paidCtrl.dispose();
      txnCtrl.dispose();
    });
  }

  void _showAccountantRejectDialog(BuildContext context, DocumentSnapshot doc) {
    final reasonCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject Approved Bill'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'This bill will be sent back to Admin for correction:',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: reasonCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Rejection Reason (Required)',
                hintText: 'e.g., Bill unclear, GST missing, Amount mismatch',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              if (reasonCtrl.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                      content: Text('Please enter a reason for rejection.')),
                );
                return;
              }
              final currentUser = FirebaseAuth.instance.currentUser;
              await doc.reference.update({
                'status': 'rejected_accountant',
                'rejectionReason': reasonCtrl.text.trim(),
                'rejectedBy':
                    currentUser?.email ?? currentUser?.uid ?? 'accountant',
              });
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Reject & Send Back to Admin',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    ).then((_) => reasonCtrl.dispose());
  }

  Widget _buildQuickMenuTile({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    String? badge,
  }) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, color: color, size: 22),
                  ),
                  if (badge != null && badge.isNotEmpty)
                    Positioned(
                      right: -6,
                      top: -4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          badge,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBillCard(BuildContext context, DocumentSnapshot doc) {
    final d = doc.data() as ExpenseRecord;
    final ts = d['createdAt'] as Timestamp?;
    final status = (d['status'] ?? '').toString();
    final dept = (d['department'] ?? '').toString();
    final billNo = (d['billNo'] ?? '').toString();
    final paymentMode = (d['paymentMode'] ?? '').toString();
    final receiptUrl = (d['receiptUrl'] ?? '').toString().trim();

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: getDepartmentColor(dept),
                  child: Icon(getDepartmentIcon(dept),
                      color: Colors.white, size: 18),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${d['title']} - Rs.${d['amount']}',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                buildStatusBadge(status),
              ],
            ),
            const SizedBox(height: 4),
            Text(
                '${d['userName']} ($dept) • ${d['category'] ?? ''}${billNo.isNotEmpty ? ' • Bill #$billNo' : ''}'),
            Text(
              '${formatDateTime(ts)} • Paid: Rs.${d['paidAmount']}${paymentMode.isNotEmpty ? ' ($paymentMode)' : ''}',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            if ((d['rejectionReason'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Rejection Reason: ${d['rejectionReason']}',
                  style: const TextStyle(
                      color: Colors.red,
                      fontSize: 12,
                      fontWeight: FontWeight.w600),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (receiptUrl.isNotEmpty)
                  TextButton.icon(
                    icon: const Icon(Icons.receipt),
                    label: const Text('View Receipt'),
                    onPressed: () => showReceiptDialog(
                      context,
                      receiptUrl,
                      '${d['department']}_${d['title']}',
                    ),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Text(
                      'No Receipt',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ),
                if (status == 'approved_admin') ...[
                  FilledButton.icon(
                    onPressed: () => _showPaymentDialog(context, doc),
                    icon: const Icon(Icons.payments, size: 16),
                    label: const Text('Pay'),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                    onPressed: () => _showAccountantRejectDialog(context, doc),
                    icon: const Icon(Icons.close, size: 16),
                    label: const Text('Reject'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('expenses')
          .where('status',
              whereIn: ['approved_admin', 'paid', 'rejected_accountant'])
          .snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = List<QueryDocumentSnapshot>.from(snap.data!.docs)
            .where((doc) => docMatchesOrg(
                doc.data() as ExpenseRecord, OrganizationSession.currentOrgId))
            .toList();
        docs.sort((a, b) {
          final aTs = (a.data() as ExpenseRecord)['createdAt'] as Timestamp?;
          final bTs = (b.data() as ExpenseRecord)['createdAt'] as Timestamp?;
          if (aTs == null && bTs == null) return 0;
          if (aTs == null) return -1;
          if (bTs == null) return 1;
          return bTs.compareTo(aTs);
        });

        double pendingPayAmount = 0;
        double paidTotalAmount = 0;
        double paidTodayAmount = 0;
        int pendingCount = 0;
        int paidCount = 0;
        int rejectedCount = 0;
        final Map<String, double> deptPaidMap = {};
        final Map<String, double> deptPendingMap = {};
        final Map<String, int> deptCountMap = {};
        final Map<String, double> catTotalMap = {};
        final Map<String, double> catPaidMap = {};
        final Map<String, int> catCountMap = {};
        final now = DateTime.now();

        final List<QueryDocumentSnapshot> pendingBills = [];

        for (final doc in docs) {
          final d = doc.data() as ExpenseRecord;
          final status = (d['status'] ?? '').toString();
          final amt = ((d['amount'] ?? 0) as num).toDouble();
          final paid = ((d['paidAmount'] ?? 0) as num).toDouble();
          final dept = (d['department'] ?? 'Other').toString();
          final cat = (d['category'] ?? 'General').toString();

          if (status == 'approved_admin') {
            pendingPayAmount += amt;
            pendingCount++;
            pendingBills.add(doc);
            deptPendingMap[dept] = (deptPendingMap[dept] ?? 0) + amt;
            deptCountMap[dept] = (deptCountMap[dept] ?? 0) + 1;
            catTotalMap[cat] = (catTotalMap[cat] ?? 0) + amt;
            catCountMap[cat] = (catCountMap[cat] ?? 0) + 1;
          } else if (status == 'paid') {
            paidTotalAmount += paid;
            paidCount++;
            deptPaidMap[dept] = (deptPaidMap[dept] ?? 0) + paid;
            deptCountMap[dept] = (deptCountMap[dept] ?? 0) + 1;
            catTotalMap[cat] = (catTotalMap[cat] ?? 0) + paid;
            catPaidMap[cat] = (catPaidMap[cat] ?? 0) + paid;
            catCountMap[cat] = (catCountMap[cat] ?? 0) + 1;

            final paidTs =
                (d['paidAt'] as Timestamp?) ?? (d['createdAt'] as Timestamp?);
            if (paidTs != null) {
              final dt = paidTs.toDate();
              if (dt.year == now.year &&
                  dt.month == now.month &&
                  dt.day == now.day) {
                paidTodayAmount += paid;
              }
            }
          } else if (status == 'rejected_accountant') {
            rejectedCount++;
          }
        }

        final sortedDeptPaid = Map<String, double>.fromEntries(
          deptPaidMap.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value)),
        );
        final sortedDeptPending = Map<String, double>.fromEntries(
          deptPendingMap.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value)),
        );
        final sortedCatTotals = Map<String, double>.fromEntries(
          catTotalMap.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value)),
        );
        final allDeptNames = <String>{
          ...deptPaidMap.keys,
          ...deptPendingMap.keys,
        }.toList()
          ..sort();

        final visibleDocs = docs.where((doc) {
          final d = doc.data() as ExpenseRecord;
          if (_filterStatus != 'All' && d['status'] != _filterStatus) {
            return false;
          }
          if (_searchQuery.trim().isNotEmpty) {
            final q = _searchQuery.toLowerCase();
            final hay =
                '${d['title']} ${d['userName']} ${d['department']} ${d['category']} ${d['billNo']}'
                    .toLowerCase();
            if (!hay.contains(q)) return false;
          }
          return true;
        }).toList();

        return Column(
          children: [
            Material(
              color: Colors.white,
              elevation: 0.5,
              child: TabBar(
                controller: _accTabCtrl,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelColor: const Color(0xFF1B5E20),
                unselectedLabelColor: Colors.black54,
                indicatorColor: const Color(0xFF1B5E20),
                labelStyle: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
                tabs: [
                  const Tab(
                    icon: Icon(Icons.grid_view_rounded, size: 18),
                    text: 'Overview',
                  ),
                  Tab(
                    icon: const Icon(Icons.payments_outlined, size: 18),
                    text: 'Bills Queue ($pendingCount)',
                  ),
                  const Tab(
                    icon: Icon(Icons.account_tree_outlined, size: 18),
                    text: 'Dept-Wise',
                  ),
                  const Tab(
                    icon: Icon(Icons.pie_chart_outline, size: 18),
                    text: 'Category-Wise',
                  ),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _accTabCtrl,
                children: [
                  // ===== TAB 0: ACCOUNTS OVERVIEW =====
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: GradientStatCard(
                                title: 'Pending Pay ($pendingCount)',
                                value:
                                    'Rs.${pendingPayAmount.toStringAsFixed(0)}',
                                icon: Icons.pending_actions,
                                colors: const [
                                  Color(0xFFE65100),
                                  Color(0xFFFB8C00)
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: GradientStatCard(
                                title: 'Total Paid ($paidCount)',
                                value:
                                    'Rs.${paidTotalAmount.toStringAsFixed(0)}',
                                icon: Icons.check_circle,
                                colors: const [
                                  Color(0xFF1B5E20),
                                  Color(0xFF43A047)
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: GradientStatCard(
                                title: 'Paid Today',
                                value:
                                    'Rs.${paidTodayAmount.toStringAsFixed(0)}',
                                icon: Icons.today,
                                colors: const [
                                  Color(0xFF0D47A1),
                                  Color(0xFF1E88E5)
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: GradientStatCard(
                                title: 'Sent Back to Admin',
                                value: '$rejectedCount',
                                icon: Icons.assignment_return_outlined,
                                colors: const [
                                  Color(0xFFC62828),
                                  Color(0xFFEF5350)
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'One-Touch Quick Access',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        GridView.count(
                          crossAxisCount: 3,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 1.12,
                          children: [
                            _buildQuickMenuTile(
                              label: 'Pending Pay',
                              icon: Icons.payments_rounded,
                              color: const Color(0xFFE65100),
                              badge: pendingCount > 0 ? '$pendingCount' : null,
                              onTap: () {
                                setState(
                                    () => _filterStatus = 'approved_admin');
                                _accTabCtrl.animateTo(1);
                              },
                            ),
                            _buildQuickMenuTile(
                              label: 'Dept-Wise',
                              icon: Icons.bar_chart_rounded,
                              color: const Color(0xFF1E88E5),
                              onTap: () => _accTabCtrl.animateTo(2),
                            ),
                            _buildQuickMenuTile(
                              label: 'Category-Wise',
                              icon: Icons.pie_chart_rounded,
                              color: const Color(0xFF00897B),
                              onTap: () => _accTabCtrl.animateTo(3),
                            ),
                            _buildQuickMenuTile(
                              label: 'Dept View',
                              icon: Icons.folder_shared_rounded,
                              color: const Color(0xFF3949AB),
                              onTap: () => widget.onNavigateToTab(1),
                            ),
                            _buildQuickMenuTile(
                              label: 'My Expense',
                              icon: Icons.add_card_rounded,
                              color: const Color(0xFF2E7D32),
                              onTap: () => widget.onNavigateToTab(2),
                            ),
                            _buildQuickMenuTile(
                              label: 'Reports & Print',
                              icon: Icons.print_rounded,
                              color: const Color(0xFF6A1B9A),
                              onTap: () => widget.onNavigateToTab(3),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Ready for Payment ($pendingCount)',
                              style: const TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.bold),
                            ),
                            TextButton(
                              onPressed: () {
                                setState(() => _filterStatus = 'All');
                                _accTabCtrl.animateTo(1);
                              },
                              child: const Text('View All Bills'),
                            ),
                          ],
                        ),
                        if (pendingBills.isEmpty)
                          const Card(
                            child: Padding(
                              padding: EdgeInsets.all(20),
                              child: Center(
                                child: Text(
                                    'All approved bills have been paid. No pending payments!'),
                              ),
                            ),
                          )
                        else
                          ...pendingBills
                              .take(5)
                              .map((doc) => _buildBillCard(context, doc)),
                      ],
                    ),
                  ),

                  // ===== TAB 1: FULL BILLS QUEUE =====
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextField(
                                decoration: const InputDecoration(
                                  hintText: 'Search employee, dept, title...',
                                  prefixIcon: Icon(Icons.search),
                                  isDense: true,
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(),
                                ),
                                onChanged: (v) =>
                                    setState(() => _searchQuery = v),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: DropdownButtonFormField<String>(
                                value: _filterStatus,
                                isDense: true,
                                decoration: const InputDecoration(
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(),
                                ),
                                items: const [
                                  DropdownMenuItem(
                                      value: 'All', child: Text('All')),
                                  DropdownMenuItem(
                                      value: 'approved_admin',
                                      child: Text('Pending Pay')),
                                  DropdownMenuItem(
                                      value: 'paid', child: Text('Paid')),
                                  DropdownMenuItem(
                                      value: 'rejected_accountant',
                                      child: Text('Rejected')),
                                ],
                                onChanged: (v) =>
                                    setState(() => _filterStatus = v ?? 'All'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: visibleDocs.isEmpty
                              ? const Center(
                                  child: Text(
                                      'No bills found for the selected filter.'),
                                )
                              : ListView.builder(
                                  itemCount: visibleDocs.length,
                                  itemBuilder: (context, i) =>
                                      _buildBillCard(context, visibleDocs[i]),
                                ),
                        ),
                      ],
                    ),
                  ),

                  // ===== TAB 2: DEPARTMENT-WISE PAID & PENDING =====
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Card(
                          color: const Color(0xFFE8F5E9),
                          elevation: 0,
                          child: ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFF1B5E20),
                              child: Icon(Icons.account_tree_rounded,
                                  color: Colors.white),
                            ),
                            title: const Text(
                              'Department-Wise Payment Summary',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            subtitle: Text(
                              'Paid: Rs.${paidTotalAmount.toStringAsFixed(0)} • Pending: Rs.${pendingPayAmount.toStringAsFixed(0)}',
                            ),
                            trailing: TextButton(
                              onPressed: () => widget.onNavigateToTab(1),
                              child: const Text('Dept View'),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        GraphicalBreakdownCard(
                          heading: 'Department-Wise Paid Amount',
                          values: sortedDeptPaid,
                          palette: const [
                            Color(0xFF2E7D32),
                            Color(0xFF1565C0),
                            Color(0xFF6A1B9A),
                            Color(0xFF00897B),
                          ],
                        ),
                        const SizedBox(height: 8),
                        GraphicalBreakdownCard(
                          heading: 'Department-Wise Pending Payment',
                          values: sortedDeptPending,
                          palette: const [
                            Color(0xFFE65100),
                            Color(0xFFD81B60),
                            Color(0xFF3949AB),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ...allDeptNames.map((dept) {
                          final paid = deptPaidMap[dept] ?? 0;
                          final pend = deptPendingMap[dept] ?? 0;
                          final cnt = deptCountMap[dept] ?? 0;
                          final color = getDepartmentColor(dept);
                          return Card(
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: color,
                                child: Icon(getDepartmentIcon(dept),
                                    color: Colors.white, size: 20),
                              ),
                              title: Text(dept,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                              subtitle: Text(
                                '$cnt Bill(s) • Paid: Rs.${paid.toStringAsFixed(0)} • Pending: Rs.${pend.toStringAsFixed(0)}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              trailing: Text(
                                'Rs.${(paid + pend).toStringAsFixed(0)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: color,
                                ),
                              ),
                              onTap: () => widget.onNavigateToTab(1),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),

                  // ===== TAB 3: CATEGORY-WISE SPEND =====
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Card(
                          color: const Color(0xFFE0F2F1),
                          elevation: 0,
                          child: ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFF00695C),
                              child: Icon(Icons.pie_chart_rounded,
                                  color: Colors.white),
                            ),
                            title: const Text(
                              'Category-Wise Accounts Breakdown',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            subtitle: Text(
                              '${sortedCatTotals.length} Active Categories',
                            ),
                            trailing: TextButton(
                              onPressed: () => widget.onNavigateToTab(3),
                              child: const Text('Reports'),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (sortedCatTotals.isEmpty)
                          const Card(
                            child: Padding(
                              padding: EdgeInsets.all(24),
                              child: Center(
                                  child: Text('No category billing data yet.')),
                            ),
                          )
                        else ...[
                          GraphicalBreakdownCard(
                            heading: 'Category-Wise Approved & Paid Spend',
                            values: sortedCatTotals,
                            palette: const [
                              Color(0xFF00897B),
                              Color(0xFF3949AB),
                              Color(0xFFD81B60),
                              Color(0xFFF4511E),
                              Color(0xFF43A047),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ...sortedCatTotals.entries.map((e) {
                            final cat = e.key;
                            final total = e.value;
                            final paid = catPaidMap[cat] ?? 0;
                            final cnt = catCountMap[cat] ?? 0;
                            return Card(
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: const Color(0xFF00695C),
                                  child: Icon(getCategoryIcon(cat),
                                      color: Colors.white, size: 20),
                                ),
                                title: Text(cat,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)),
                                subtitle: Text(
                                  '$cnt Bill(s) • Paid: Rs.${paid.toStringAsFixed(0)} • Pending: Rs.${(total - paid).clamp(0, double.infinity).toStringAsFixed(0)}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                trailing: Text(
                                  'Rs.${total.toStringAsFixed(0)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF00695C),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}


// ==================== BULK EXCEL IMPORT & EXPORT SERVICE ====================
String _excelCellToString(xl.Data? cell) {
  final v = cell?.value;
  if (v == null) return '';
  if (v is xl.IntCellValue) return v.value.toString();
  if (v is xl.DoubleCellValue) {
    if (v.value == v.value.truncateToDouble()) {
      return v.value.toInt().toString();
    }
    return v.value.toString();
  }
  return v.toString().trim();
}

class BulkImportReport {
  int departmentsAdded = 0;
  int departmentsSkipped = 0;
  int categoriesAdded = 0;
  int categoriesSkipped = 0;
  int usersAdded = 0;
  int usersSkipped = 0;
  int usersFailed = 0;
  final List<String> logs = <String>[];

  int get totalAdded => departmentsAdded + categoriesAdded + usersAdded;
}

class BulkExcelService {
  static Uint8List buildSampleTemplateBytes() {
    final excel = xl.Excel.createExcel();
    final boldStyle = xl.CellStyle(bold: true);

    // Sheet 1: Departments
    final deptSheet = excel['Departments'];
    excel.setDefaultSheet('Departments');
    deptSheet.appendRow([xl.TextCellValue('Department Name')]);
    deptSheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0))
        .cellStyle = boldStyle;
    for (final sample in [
      'Panchakarma',
      'Hospital & OPD',
      'Dravyaguna',
      'Accounts',
      'Admin Office',
    ]) {
      deptSheet.appendRow([xl.TextCellValue(sample)]);
    }

    // Sheet 2: Categories
    final catSheet = excel['Categories'];
    catSheet.appendRow([xl.TextCellValue('Category Name')]);
    catSheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0))
        .cellStyle = boldStyle;
    for (final sample in [
      'Hostel & Mess',
      'Library & Journals',
      'Medical Camp',
    ]) {
      catSheet.appendRow([xl.TextCellValue(sample)]);
    }

    // Sheet 3: Users
    final userSheet = excel['Users'];
    userSheet.appendRow([
      xl.TextCellValue('Full Name'),
      xl.TextCellValue('Email ID'),
      xl.TextCellValue('Password'),
      xl.TextCellValue('Department'),
      xl.TextCellValue('Role'),
    ]);
    for (int c = 0; c < 5; c++) {
      userSheet
          .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
          .cellStyle = boldStyle;
    }
    userSheet.appendRow([
      xl.TextCellValue('Dr. Amit Sharma'),
      xl.TextCellValue('amit.sharma@rpam.org'),
      xl.TextCellValue('Rpam@1234'),
      xl.TextCellValue('Panchakarma'),
      xl.TextCellValue('employee'),
    ]);
    userSheet.appendRow([
      xl.TextCellValue('Priya Patil'),
      xl.TextCellValue('accounts@rpam.org'),
      xl.TextCellValue('Acc@1234'),
      xl.TextCellValue('Accounts'),
      xl.TextCellValue('accountant'),
    ]);

    if (excel.tables.containsKey('Sheet1')) {
      excel.delete('Sheet1');
    }
    return Uint8List.fromList(excel.encode() ?? <int>[]);
  }

  static Future<Uint8List> buildMasterExportBytes({
    bool includeDepartments = true,
    bool includeCategories = true,
    bool includeUsers = true,
  }) async {
    final excel = xl.Excel.createExcel();
    final boldStyle = xl.CellStyle(bold: true);
    String? firstSheet;

    if (includeDepartments) {
      final snap = await FirebaseFirestore.instance
          .collection('departments')
          .orderBy('name')
          .get();
      final sheet = excel['Departments'];
      firstSheet ??= 'Departments';
      sheet.appendRow([
        xl.TextCellValue('Department Name'),
        xl.TextCellValue('Created At'),
      ]);
      for (int c = 0; c < 2; c++) {
        sheet
            .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
            .cellStyle = boldStyle;
      }
      for (final doc in snap.docs) {
        final d = doc.data();
        if (!docMatchesOrg(d, OrganizationSession.currentOrgId)) continue;
        sheet.appendRow([
          xl.TextCellValue((d['name'] ?? '').toString()),
          xl.TextCellValue(formatDateTime(d['createdAt'] as Timestamp?)),
        ]);
      }
    }

    if (includeCategories) {
      final snap = await FirebaseFirestore.instance
          .collection('categories')
          .orderBy('name')
          .get();
      final allCats = mergeCategories(snap);
      final defaultSet =
          expenseCategories.map((e) => e.toLowerCase()).toSet();
      final sheet = excel['Categories'];
      firstSheet ??= 'Categories';
      sheet.appendRow([
        xl.TextCellValue('Category Name'),
        xl.TextCellValue('Type'),
      ]);
      for (int c = 0; c < 2; c++) {
        sheet
            .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
            .cellStyle = boldStyle;
      }
      for (final cat in allCats) {
        sheet.appendRow([
          xl.TextCellValue(cat),
          xl.TextCellValue(
              defaultSet.contains(cat.toLowerCase()) ? 'Default' : 'Custom'),
        ]);
      }
    }

    if (includeUsers) {
      final snap = await FirebaseFirestore.instance.collection('users').get();
      final sheet = excel['Users'];
      firstSheet ??= 'Users';
      sheet.appendRow([
        xl.TextCellValue('Full Name'),
        xl.TextCellValue('Email ID'),
        xl.TextCellValue('Password'),
        xl.TextCellValue('Department'),
        xl.TextCellValue('Role'),
        xl.TextCellValue('Last Login'),
        xl.TextCellValue('Last Device'),
        xl.TextCellValue('Last IP'),
      ]);
      for (int c = 0; c < 8; c++) {
        sheet
            .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
            .cellStyle = boldStyle;
      }
      for (final doc in snap.docs) {
        final u = doc.data();
        if (u['role'] == 'super_admin') continue;
        if (!docMatchesOrg(u, OrganizationSession.currentOrgId)) continue;
        sheet.appendRow([
          xl.TextCellValue((u['name'] ?? '').toString()),
          xl.TextCellValue((u['email'] ?? '').toString()),
          xl.TextCellValue(''),
          xl.TextCellValue((u['department'] ?? '').toString()),
          xl.TextCellValue((u['role'] ?? 'employee').toString()),
          xl.TextCellValue(formatDateTime(u['lastLoginAt'] as Timestamp?)),
          xl.TextCellValue((u['lastDevice'] ?? '').toString()),
          xl.TextCellValue((u['lastIp'] ?? '').toString()),
        ]);
      }
    }

    if (firstSheet != null) {
      excel.setDefaultSheet(firstSheet);
      if (excel.tables.containsKey('Sheet1')) {
        excel.delete('Sheet1');
      }
    }
    return Uint8List.fromList(excel.encode() ?? <int>[]);
  }

  static Future<BulkImportReport> importFromExcelBytes(
    Uint8List bytes, {
    void Function(String status, double progress)? onProgress,
  }) async {
    final report = BulkImportReport();
    final excel = xl.Excel.decodeBytes(bytes);

    if (excel.tables.isEmpty) {
      report.logs.add('Excel file contains no worksheets.');
      return report;
    }

    onProgress?.call('Reading existing records from database...', 0.05);

    final activeOrgId = OrganizationSession.currentOrgId;

    final existingDeptSnap =
        await FirebaseFirestore.instance.collection('departments').get();
    final existingDepts = <String>{
      for (final doc in existingDeptSnap.docs)
        if (docMatchesOrg(doc.data(), activeOrgId))
          (doc.data()['name'] ?? '').toString().trim().toLowerCase(),
    };

    final existingCatSnap =
        await FirebaseFirestore.instance.collection('categories').get();
    final existingCats = <String>{
      for (final c in mergeCategories(existingCatSnap, orgId: activeOrgId))
        c.toLowerCase(),
    };

    final existingUsersSnap =
        await FirebaseFirestore.instance.collection('users').get();
    final existingEmails = <String>{
      for (final doc in existingUsersSnap.docs)
        (doc.data()['email'] ?? '').toString().trim().toLowerCase(),
    };

    final List<List<String>> deptRows = [];
    final List<List<String>> catRows = [];
    final List<List<String>> userRows = [];

    for (final entry in excel.tables.entries) {
      final sheetName = entry.key.trim().toLowerCase();
      final rawRows = entry.value.rows
          .map((row) => row.map(_excelCellToString).toList())
          .where((row) => row.any((cell) => cell.isNotEmpty))
          .toList();
      if (rawRows.isEmpty) continue;

      final firstRowLower =
          rawRows.first.map((c) => c.toLowerCase()).join(' ');

      if (sheetName.contains('dept') || sheetName.contains('department')) {
        deptRows.addAll(rawRows);
      } else if (sheetName.contains('cat')) {
        catRows.addAll(rawRows);
      } else if (sheetName.contains('user') ||
          sheetName.contains('emp') ||
          sheetName.contains('staff')) {
        userRows.addAll(rawRows);
      } else {
        // Fallback auto-detection by header columns for single-sheet uploads
        if (firstRowLower.contains('email') &&
            (firstRowLower.contains('password') ||
                firstRowLower.contains('pass'))) {
          userRows.addAll(rawRows);
        } else if (firstRowLower.contains('category')) {
          catRows.addAll(rawRows);
        } else if (firstRowLower.contains('department') ||
            firstRowLower.contains('dept')) {
          deptRows.addAll(rawRows);
        } else {
          report.logs.add(
              'Skipped unrecognized sheet "${entry.key}". Rename sheet to Departments, Categories, or Users.');
        }
      }
    }

    // 1. Import Departments
    if (deptRows.isNotEmpty) {
      onProgress?.call('Importing departments...', 0.2);
      for (int i = 0; i < deptRows.length; i++) {
        final name = deptRows[i].isNotEmpty ? deptRows[i][0].trim() : '';
        if (name.isEmpty) continue;
        final lower = name.toLowerCase();
        if (i == 0 &&
            (lower == 'department' ||
                lower == 'department name' ||
                lower == 'name')) {
          continue;
        }
        if (existingDepts.contains(lower)) {
          report.departmentsSkipped++;
          continue;
        }
        await FirebaseFirestore.instance.collection('departments').add({
          'orgId': activeOrgId,
          'name': name,
          'createdAt': FieldValue.serverTimestamp(),
        });
        existingDepts.add(lower);
        report.departmentsAdded++;
        report.logs.add('Department added: $name');
      }
    }

    // 2. Import Categories
    if (catRows.isNotEmpty) {
      onProgress?.call('Importing categories...', 0.35);
      for (int i = 0; i < catRows.length; i++) {
        final name = catRows[i].isNotEmpty ? catRows[i][0].trim() : '';
        if (name.isEmpty) continue;
        final lower = name.toLowerCase();
        if (i == 0 &&
            (lower == 'category' ||
                lower == 'category name' ||
                lower == 'name')) {
          continue;
        }
        if (existingCats.contains(lower)) {
          report.categoriesSkipped++;
          continue;
        }
        await FirebaseFirestore.instance.collection('categories').add({
          'orgId': activeOrgId,
          'name': name,
          'createdAt': FieldValue.serverTimestamp(),
        });
        existingCats.add(lower);
        report.categoriesAdded++;
        report.logs.add('Category added: $name');
      }
    }

    // 3. Bulk Register Users (with Email ID & Password)
    if (userRows.isNotEmpty) {
      int nameIdx = 0;
      int emailIdx = 1;
      int passIdx = 2;
      int deptIdx = 3;
      int roleIdx = 4;
      int startRow = 0;

      final headerCells =
          userRows.first.map((c) => c.trim().toLowerCase()).toList();
      final hasHeader = headerCells.any((c) =>
          c.contains('email') ||
          c.contains('password') ||
          c.contains('full name') ||
          c == 'name');
      if (hasHeader) {
        startRow = 1;
        for (int c = 0; c < headerCells.length; c++) {
          final h = headerCells[c];
          if (h.contains('name')) nameIdx = c;
          if (h.contains('email') || h.contains('user id')) emailIdx = c;
          if (h.contains('pass')) passIdx = c;
          if (h.contains('dept') || h.contains('department')) deptIdx = c;
          if (h.contains('role')) roleIdx = c;
        }
      }

      final totalToProcess = (userRows.length - startRow).clamp(0, 100000);
      FirebaseApp? tempApp;
      try {
        if (totalToProcess > 0) {
          tempApp = await Firebase.initializeApp(
            name: 'TempBulkCreate_${DateTime.now().millisecondsSinceEpoch}',
            options: Firebase.app().options,
          );
          final tempAuth = FirebaseAuth.instanceFor(app: tempApp);

          for (int i = startRow; i < userRows.length; i++) {
            final row = userRows[i];
            final rowNum = i + 1;
            final progress = 0.4 +
                (0.58 * ((i - startRow + 1) / (totalToProcess == 0 ? 1 : totalToProcess)));

            String getCol(int idx) =>
                idx >= 0 && idx < row.length ? row[idx].trim() : '';

            final name = getCol(nameIdx);
            final email = getCol(emailIdx);
            final password = getCol(passIdx);
            final dept = getCol(deptIdx);
            final rawRole = getCol(roleIdx).toLowerCase();

            onProgress?.call(
              'Registering user ${i - startRow + 1} of $totalToProcess ($email)...',
              progress,
            );

            if (name.isEmpty && email.isEmpty) continue;

            if (name.isEmpty || email.isEmpty || !email.contains('@')) {
              report.usersFailed++;
              report.logs.add(
                  'Row $rowNum ($email): Skipped — valid Full Name and Email ID are required.');
              continue;
            }

            if (existingEmails.contains(email.toLowerCase())) {
              report.usersSkipped++;
              report.logs.add('Row $rowNum ($email): Already registered (skipped).');
              continue;
            }

            if (password.length < 6) {
              report.usersFailed++;
              report.logs.add(
                  'Row $rowNum ($email): Failed — password must be at least 6 characters.');
              continue;
            }

            final assignedDept = dept.isNotEmpty ? dept : 'General';
            if (!existingDepts.contains(assignedDept.toLowerCase())) {
              await FirebaseFirestore.instance.collection('departments').add({
                'orgId': activeOrgId,
                'name': assignedDept,
                'createdAt': FieldValue.serverTimestamp(),
              });
              existingDepts.add(assignedDept.toLowerCase());
              report.departmentsAdded++;
              report.logs.add('Auto-created department: $assignedDept');
            }

            final role = rawRole == 'admin'
                ? 'admin'
                : rawRole == 'accountant'
                    ? 'accountant'
                    : 'employee';

            try {
              final cred = await tempAuth.createUserWithEmailAndPassword(
                email: email,
                password: password,
              );
              await FirebaseFirestore.instance
                  .collection('users')
                  .doc(cred.user!.uid)
                  .set({
                'orgId': activeOrgId,
                'uid': cred.user!.uid,
                'name': name,
                'email': email,
                'department': assignedDept,
                'role': role,
                'photoUrl': '',
                'lastDevice': 'Not logged in yet',
                'lastIp': '-',
                'createdAt': FieldValue.serverTimestamp(),
              });
              await tempAuth.signOut();
              existingEmails.add(email.toLowerCase());
              report.usersAdded++;
              report.logs.add('Registered: $name ($email) — $assignedDept [$role]');
            } on FirebaseAuthException catch (e) {
              if (e.code == 'email-already-in-use') {
                report.usersSkipped++;
                report.logs.add(
                    'Row $rowNum ($email): Already exists in Auth (skipped).');
              } else {
                report.usersFailed++;
                report.logs
                    .add('Row $rowNum ($email): Auth error — ${e.message ?? e.code}');
              }
            } catch (e) {
              report.usersFailed++;
              report.logs.add('Row $rowNum ($email): Error — $e');
            }
          }
        }
      } finally {
        await tempApp?.delete();
      }
    }

    onProgress?.call('Bulk import completed!', 1.0);
    return report;
  }
}

// ==================== BULK EXCEL IMPORT & EXPORT SCREEN ====================
class BulkExcelScreen extends StatefulWidget {
  final String initialExportScope;
  const BulkExcelScreen({
    super.key,
    this.initialExportScope = 'all',
  });

  @override
  State<BulkExcelScreen> createState() => _BulkExcelScreenState();
}

class _BulkExcelScreenState extends State<BulkExcelScreen> {
  late String _exportScope;
  bool _busy = false;
  String _progressText = '';
  double _progressValue = 0;
  BulkImportReport? _lastReport;

  @override
  void initState() {
    super.initState();
    _exportScope = widget.initialExportScope;
  }

  Future<void> _handleTemplateAction(String action) async {
    setState(() {
      _busy = true;
      _progressText = 'Generating sample Excel template...';
      _progressValue = 0.4;
    });
    try {
      final bytes = BulkExcelService.buildSampleTemplateBytes();
      final file = await ReportExportService.saveFile(
        bytes: bytes,
        fileName: 'RPAM_Bulk_Registration_Template.xlsx',
      );
      if (action == 'share') {
        await Share.shareXFiles(
          [XFile(file.path)],
          text: 'RPAM Bulk Registration Excel Template (Departments, Categories, Users)',
        );
      } else if (action == 'view') {
        final res = await OpenFilex.open(file.path);
        if (res.type != ResultType.done && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  'Template saved at ${file.path}. No Excel app found (${res.message}).'),
            ),
          );
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Template downloaded: ${file.path}'),
            backgroundColor: Colors.green,
            action: SnackBarAction(
              label: 'VIEW',
              textColor: Colors.white,
              onPressed: () => OpenFilex.open(file.path),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Template error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressText = '';
        });
      }
    }
  }

  Future<void> _handleExportAction(String action) async {
    setState(() {
      _busy = true;
      _progressText = 'Exporting records to Excel...';
      _progressValue = 0.5;
    });
    try {
      final bytes = await BulkExcelService.buildMasterExportBytes(
        includeDepartments: _exportScope == 'all' || _exportScope == 'departments',
        includeCategories: _exportScope == 'all' || _exportScope == 'categories',
        includeUsers: _exportScope == 'all' || _exportScope == 'users',
      );
      final fileName =
          'RPAM_Export_${_sanitizeFilePart(_exportScope)}_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';
      final file = await ReportExportService.saveFile(
        bytes: bytes,
        fileName: fileName,
      );
      if (action == 'share') {
        await Share.shareXFiles(
          [XFile(file.path)],
          text: 'RPAM Master Data Export ($_exportScope)',
        );
      } else if (action == 'view') {
        final res = await OpenFilex.open(file.path);
        if (res.type != ResultType.done && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  'Excel exported at ${file.path}. No Excel app found (${res.message}).'),
            ),
          );
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Exported Excel saved: ${file.path}'),
            backgroundColor: Colors.green,
            action: SnackBarAction(
              label: 'VIEW',
              textColor: Colors.white,
              onPressed: () => OpenFilex.open(file.path),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressText = '';
        });
      }
    }
  }

  Future<void> _pickAndImportExcel() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;

      final picked = result.files.first;
      Uint8List? bytes = picked.bytes;
      if (bytes == null && picked.path != null) {
        bytes = await File(picked.path!).readAsBytes();
      }
      if (bytes == null || bytes.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not read the selected Excel file.'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }

      setState(() {
        _busy = true;
        _progressText = 'Starting import for ${picked.name}...';
        _progressValue = 0.05;
        _lastReport = null;
      });

      final report = await BulkExcelService.importFromExcelBytes(
        bytes,
        onProgress: (status, progress) {
          if (mounted) {
            setState(() {
              _progressText = status;
              _progressValue = progress;
            });
          }
        },
      );

      if (mounted) {
        setState(() => _lastReport = report);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Import finished: ${report.usersAdded} Users, ${report.departmentsAdded} Depts, ${report.categoriesAdded} Categories added.',
            ),
            backgroundColor:
                report.usersFailed > 0 ? Colors.orange.shade800 : Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Import failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressText = '';
        });
      }
    }
  }

  Widget _buildStatChip(String label, int value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '$label: $value',
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.bold,
          fontSize: 12,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bulk Excel Import & Export'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_busy) ...[
              Card(
                color: const Color(0xFFE8F5E9),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _progressText.isEmpty ? 'Processing...' : _progressText,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(value: _progressValue),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],

            // CARD 1: SAMPLE TEMPLATE
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.file_copy_outlined,
                            color: Color(0xFF1B5E20)),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '1. Download Sample Excel Template (.xlsx)',
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Contains 3 ready-to-fill sheets:\n'
                      '• Departments: Department Name\n'
                      '• Categories: Category Name\n'
                      '• Users: Full Name, Email ID, Password, Department, Role (employee / accountant / admin)',
                      style: TextStyle(fontSize: 12, color: Colors.black87),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _busy
                                ? null
                                : () => _handleTemplateAction('download'),
                            icon: const Icon(Icons.download, size: 17),
                            label: const Text('Download'),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busy
                                ? null
                                : () => _handleTemplateAction('share'),
                            icon: const Icon(Icons.share, size: 17),
                            label: const Text('Share'),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busy
                                ? null
                                : () => _handleTemplateAction('view'),
                            icon: const Icon(Icons.open_in_new, size: 17),
                            label: const Text('View'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),

            // CARD 2: BULK IMPORT
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.upload_file_rounded,
                            color: Color(0xFF0D47A1)),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '2. Bulk Import from Excel (.xlsx)',
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Upload a filled multi-sheet or single-sheet .xlsx file to bulk register users (with Email ID & Password), departments, and categories. Existing records are safely skipped and missing departments are created automatically.',
                      style: TextStyle(fontSize: 12, color: Colors.black87),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0D47A1),
                        ),
                        onPressed: _busy ? null : _pickAndImportExcel,
                        icon: const Icon(Icons.file_upload),
                        label: const Text('Select Excel File (.xlsx) & Import'),
                      ),
                    ),
                    if (_lastReport != null) ...[
                      const Divider(height: 24),
                      const Text(
                        'Import Summary',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _buildStatChip('Users Added', _lastReport!.usersAdded,
                              Colors.green.shade800),
                          _buildStatChip('Depts Added',
                              _lastReport!.departmentsAdded, Colors.blue.shade800),
                          _buildStatChip('Categories Added',
                              _lastReport!.categoriesAdded, Colors.purple.shade800),
                          _buildStatChip(
                              'Skipped',
                              _lastReport!.usersSkipped +
                                  _lastReport!.departmentsSkipped +
                                  _lastReport!.categoriesSkipped,
                              Colors.orange.shade800),
                          _buildStatChip('Failed', _lastReport!.usersFailed,
                              Colors.red.shade800),
                        ],
                      ),
                      if (_lastReport!.logs.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          constraints: const BoxConstraints(maxHeight: 220),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.grey.shade300),
                          ),
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: _lastReport!.logs.length,
                            itemBuilder: (_, idx) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Text(
                                '• ${_lastReport!.logs[idx]}',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),

            // CARD 3: EXPORT EXISTING DATA
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.table_chart_outlined,
                            color: Color(0xFF6A1B9A)),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '3. Export Existing Data to Excel (.xlsx)',
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Export registered users, departments, and categories into a formatted Excel workbook.',
                      style: TextStyle(fontSize: 12, color: Colors.black87),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('All Data'),
                          selected: _exportScope == 'all',
                          onSelected: (_) =>
                              setState(() => _exportScope = 'all'),
                        ),
                        ChoiceChip(
                          label: const Text('Users Only'),
                          selected: _exportScope == 'users',
                          onSelected: (_) =>
                              setState(() => _exportScope = 'users'),
                        ),
                        ChoiceChip(
                          label: const Text('Departments'),
                          selected: _exportScope == 'departments',
                          onSelected: (_) =>
                              setState(() => _exportScope = 'departments'),
                        ),
                        ChoiceChip(
                          label: const Text('Categories'),
                          selected: _exportScope == 'categories',
                          onSelected: (_) =>
                              setState(() => _exportScope = 'categories'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.tonalIcon(
                            onPressed: _busy
                                ? null
                                : () => _handleExportAction('download'),
                            icon: const Icon(Icons.download, size: 17),
                            label: const Text('Download'),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busy
                                ? null
                                : () => _handleExportAction('share'),
                            icon: const Icon(Icons.share, size: 17),
                            label: const Text('Share'),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busy
                                ? null
                                : () => _handleExportAction('view'),
                            icon: const Icon(Icons.open_in_new, size: 17),
                            label: const Text('View'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


// ==================== ADMIN DELETE USER ENTRIES DASHBOARD TAB ====================
class AdminDeleteEntriesTab extends StatefulWidget {
  const AdminDeleteEntriesTab({super.key});

  @override
  State<AdminDeleteEntriesTab> createState() => _AdminDeleteEntriesTabState();
}

class _AdminDeleteEntriesTabState extends State<AdminDeleteEntriesTab> {
  bool _showDeletedArchive = false;
  String _statusFilter = 'All';
  String _searchQuery = '';
  final Set<String> _selectedIds = <String>{};
  bool _busy = false;

  Future<void> _deleteEntries(
    List<QueryDocumentSnapshot> targetDocs, {
    required String reason,
  }) async {
    setState(() => _busy = true);
    try {
      final adminEmail = FirebaseAuth.instance.currentUser?.email ??
          FirebaseAuth.instance.currentUser?.uid ??
          'admin';
      final db = FirebaseFirestore.instance;

      for (int i = 0; i < targetDocs.length; i += 200) {
        final chunk = targetDocs.sublist(
          i,
          (i + 200).clamp(0, targetDocs.length),
        );
        final batch = db.batch();
        for (final doc in chunk) {
          final original = doc.data() as ExpenseRecord;
          batch.set(db.collection('deleted_expenses').doc(doc.id), {
            'orgId': OrganizationSession.currentOrgId,
            'originalId': doc.id,
            'originalData': original,
            'title': original['title'] ?? '',
            'userName': original['userName'] ?? '',
            'department': original['department'] ?? '',
            'category': original['category'] ?? '',
            'amount': original['amount'] ?? 0,
            'status': original['status'] ?? '',
            'deletedBy': adminEmail,
            'deleteReason': reason,
            'deletedAt': FieldValue.serverTimestamp(),
          });
          batch.delete(doc.reference);
        }
        await batch.commit();
      }

      if (mounted) {
        setState(() => _selectedIds.clear());
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Deleted ${targetDocs.length} entry(s). Archived safely in Deleted Archive for recovery.',
            ),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Delete error: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmDeleteDialog(
      List<QueryDocumentSnapshot> targetDocs) async {
    if (targetDocs.isEmpty) return;
    final reasonCtrl = TextEditingController();
    final isBulk = targetDocs.length > 1;
    final first = targetDocs.first.data() as ExpenseRecord;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.delete_forever, color: Colors.red),
            const SizedBox(width: 8),
            Expanded(
              child: Text(isBulk
                  ? 'Delete ${targetDocs.length} Entries?'
                  : 'Delete Expense Entry?'),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isBulk
                    ? 'You are about to delete ${targetDocs.length} selected user expense entries (including approved/pending records).'
                    : 'Entry: "${first['title']}" — Rs.${first['amount']}\nBy: ${first['userName']} (${first['department']})\nStatus: ${_formatStatusText((first['status'] ?? '').toString())}',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 8),
              const Text(
                'A safety copy will be stored in Deleted Archive so you can restore it later if needed.',
                style: TextStyle(fontSize: 11.5, color: Colors.black54),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Delete Reason (Optional)',
                  hintText: 'e.g., Duplicate claim, entered by mistake',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.delete, size: 17),
            label: Text(isBulk ? 'Delete All' : 'Delete Entry'),
          ),
        ],
      ),
    );

    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    if (confirmed == true) {
      await _deleteEntries(targetDocs, reason: reason);
    }
  }

  Future<void> _restoreArchivedEntry(DocumentSnapshot archiveDoc) async {
    setState(() => _busy = true);
    try {
      final data = archiveDoc.data() as ExpenseRecord;
      final original = data['originalData'] as Map<String, dynamic>?;
      final originalId = (data['originalId'] ?? archiveDoc.id).toString();
      if (original == null) {
        throw Exception('Original entry payload is missing.');
      }
      final db = FirebaseFirestore.instance;
      final batch = db.batch();
      batch.set(db.collection('expenses').doc(originalId), original);
      batch.delete(archiveDoc.reference);
      await batch.commit();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Expense entry restored successfully!'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Restore error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _permanentlyPurgeArchive(DocumentSnapshot archiveDoc) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Permanently Purge Entry?'),
        content: const Text(
          'This will permanently remove the entry from Deleted Archive. It can only be recovered from a Backup file afterward.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Purge Forever'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await archiveDoc.reference.delete();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Entry permanently purged from archive.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: false,
                label: Text('Active Entries'),
                icon: Icon(Icons.delete_sweep_outlined, size: 17),
              ),
              ButtonSegment(
                value: true,
                label: Text('Deleted Archive'),
                icon: Icon(Icons.restore_from_trash, size: 17),
              ),
            ],
            selected: {_showDeletedArchive},
            onSelectionChanged: (s) => setState(() {
              _showDeletedArchive = s.first;
              _selectedIds.clear();
            }),
          ),
        ),
        if (_busy) const LinearProgressIndicator(),
        Expanded(
          child: _showDeletedArchive
              ? _buildDeletedArchiveView()
              : _buildActiveDeleteView(),
        ),
      ],
    );
  }

  Widget _buildActiveDeleteView() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('expenses')
          .orderBy('createdAt', descending: true)
          .snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final allDocs = snap.data!.docs
            .where((doc) => docMatchesOrg(
                doc.data() as ExpenseRecord, OrganizationSession.currentOrgId))
            .toList();
        int pendingCnt = 0;
        int approvedCnt = 0;
        for (final doc in allDocs) {
          final st = ((doc.data() as ExpenseRecord)['status'] ?? '').toString();
          if (st == 'pending_admin') pendingCnt++;
          if (st == 'approved_admin') approvedCnt++;
        }

        final visibleDocs = allDocs.where((doc) {
          final d = doc.data() as ExpenseRecord;
          if (_statusFilter != 'All' && d['status'] != _statusFilter) {
            return false;
          }
          if (_searchQuery.trim().isNotEmpty) {
            final q = _searchQuery.toLowerCase();
            final hay =
                '${d['title']} ${d['userName']} ${d['department']} ${d['category']} ${d['billNo']}'
                    .toLowerCase();
            if (!hay.contains(q)) return false;
          }
          return true;
        }).toList();

        final selectedDocs =
            visibleDocs.where((d) => _selectedIds.contains(d.id)).toList();

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            children: [
              Card(
                color: Colors.red.shade50,
                elevation: 0,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.admin_panel_settings,
                          color: Colors.red, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Pending: $pendingCnt • Approved: $approvedCnt • Total: ${allDocs.length}',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12.5),
                        ),
                      ),
                      if (selectedDocs.isNotEmpty)
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.red,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          onPressed: _busy
                              ? null
                              : () => _confirmDeleteDialog(selectedDocs),
                          icon: const Icon(Icons.delete, size: 16),
                          label: Text('Delete (${selectedDocs.length})',
                              style: const TextStyle(fontSize: 12)),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      decoration: const InputDecoration(
                        hintText: 'Search user, title, dept, bill...',
                        prefixIcon: Icon(Icons.search),
                        isDense: true,
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => setState(() => _searchQuery = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      value: _statusFilter,
                      isDense: true,
                      decoration: const InputDecoration(
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'All', child: Text('All')),
                        DropdownMenuItem(
                            value: 'pending_admin', child: Text('Pending')),
                        DropdownMenuItem(
                            value: 'approved_admin', child: Text('Approved')),
                        DropdownMenuItem(value: 'paid', child: Text('Paid')),
                        DropdownMenuItem(
                            value: 'rejected_accountant',
                            child: Text('Acc Rejected')),
                        DropdownMenuItem(
                            value: 'rejected', child: Text('Admin Rejected')),
                      ],
                      onChanged: (v) => setState(() {
                        _statusFilter = v ?? 'All';
                        _selectedIds.clear();
                      }),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Expanded(
                child: visibleDocs.isEmpty
                    ? const Center(
                        child: Text('No entries found matching this filter.'),
                      )
                    : ListView.builder(
                        itemCount: visibleDocs.length,
                        itemBuilder: (context, i) {
                          final doc = visibleDocs[i];
                          final d = doc.data() as ExpenseRecord;
                          final ts = d['createdAt'] as Timestamp?;
                          final status = (d['status'] ?? '').toString();
                          final isSelected = _selectedIds.contains(doc.id);

                          return Card(
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            child: ListTile(
                              leading: Checkbox(
                                value: isSelected,
                                onChanged: (v) {
                                  setState(() {
                                    if (v == true) {
                                      _selectedIds.add(doc.id);
                                    } else {
                                      _selectedIds.remove(doc.id);
                                    }
                                  });
                                },
                              ),
                              title: Text(
                                '${d['title']} - Rs.${d['amount']}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 14),
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${d['userName']} (${d['department']}) • ${d['category'] ?? ''}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  const SizedBox(height: 3),
                                  Row(
                                    children: [
                                      buildStatusBadge(status),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          formatDateTime(ts),
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: Colors.black54),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              trailing: IconButton(
                                icon: const Icon(Icons.delete_outline,
                                    color: Colors.red),
                                tooltip: 'Delete Entry',
                                onPressed: _busy
                                    ? null
                                    : () => _confirmDeleteDialog([doc]),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDeletedArchiveView() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('deleted_expenses')
          .orderBy('deletedAt', descending: true)
          .snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snap.data!.docs
            .where((doc) => docMatchesOrg(
                doc.data() as ExpenseRecord, OrganizationSession.currentOrgId))
            .toList();
        if (docs.isEmpty) {
          return const Center(
            child: Text('Deleted Archive is empty.'),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          itemCount: docs.length,
          itemBuilder: (context, i) {
            final doc = docs[i];
            final d = doc.data() as ExpenseRecord;
            final delTs = d['deletedAt'] as Timestamp?;
            final reason = (d['deleteReason'] ?? '').toString();
            return Card(
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFFFEBEE),
                  child: Icon(Icons.restore_from_trash, color: Colors.red),
                ),
                title: Text(
                  '${d['title']} - Rs.${d['amount']}',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 14),
                ),
                subtitle: Text(
                  '${d['userName']} (${d['department']}) • Deleted by ${d['deletedBy'] ?? 'admin'}\n'
                  '${formatDateTime(delTs)}${reason.isNotEmpty ? ' • Reason: $reason' : ''}',
                  style: const TextStyle(fontSize: 11.5),
                ),
                isThreeLine: true,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.restore, color: Colors.green),
                      tooltip: 'Restore Entry',
                      onPressed:
                          _busy ? null : () => _restoreArchivedEntry(doc),
                    ),
                    IconButton(
                      icon:
                          const Icon(Icons.delete_forever, color: Colors.red),
                      tooltip: 'Purge Permanently',
                      onPressed:
                          _busy ? null : () => _permanentlyPurgeArchive(doc),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

// ==================== AUTOMATIC & MANUAL DAILY INCREMENTAL BACKUP ENGINE ====================
class BackupRecordMeta {
  final String id;
  final String type; // 'full' or 'incremental'
  final String trigger; // 'auto' or 'manual'
  final int createdAtMs;
  final String dateKey;
  final String fileName;
  final String baseBackupId;
  final String parentBackupId;
  final int upsertedCount;
  final int deletedCount;
  final int totalDocs;
  final int sizeBytes;

  const BackupRecordMeta({
    required this.id,
    required this.type,
    required this.trigger,
    required this.createdAtMs,
    required this.dateKey,
    required this.fileName,
    required this.baseBackupId,
    required this.parentBackupId,
    required this.upsertedCount,
    required this.deletedCount,
    required this.totalDocs,
    required this.sizeBytes,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'trigger': trigger,
        'createdAtMs': createdAtMs,
        'dateKey': dateKey,
        'fileName': fileName,
        'baseBackupId': baseBackupId,
        'parentBackupId': parentBackupId,
        'upsertedCount': upsertedCount,
        'deletedCount': deletedCount,
        'totalDocs': totalDocs,
        'sizeBytes': sizeBytes,
      };

  factory BackupRecordMeta.fromJson(Map<String, dynamic> m) => BackupRecordMeta(
        id: (m['id'] ?? '').toString(),
        type: (m['type'] ?? 'full').toString(),
        trigger: (m['trigger'] ?? 'manual').toString(),
        createdAtMs: ((m['createdAtMs'] ?? 0) as num).toInt(),
        dateKey: (m['dateKey'] ?? '').toString(),
        fileName: (m['fileName'] ?? '').toString(),
        baseBackupId: (m['baseBackupId'] ?? '').toString(),
        parentBackupId: (m['parentBackupId'] ?? '').toString(),
        upsertedCount: ((m['upsertedCount'] ?? 0) as num).toInt(),
        deletedCount: ((m['deletedCount'] ?? 0) as num).toInt(),
        totalDocs: ((m['totalDocs'] ?? 0) as num).toInt(),
        sizeBytes: ((m['sizeBytes'] ?? 0) as num).toInt(),
      );
}

class BackupManifest {
  bool autoEnabled;
  String lastBackupDate;
  int lastBackupAtMs;
  String lastBackupId;
  String baseBackupId;
  Map<String, Map<String, String>> docHashes;
  List<BackupRecordMeta> history;

  BackupManifest({
    this.autoEnabled = true,
    this.lastBackupDate = '',
    this.lastBackupAtMs = 0,
    this.lastBackupId = '',
    this.baseBackupId = '',
    Map<String, Map<String, String>>? docHashes,
    List<BackupRecordMeta>? history,
  })  : docHashes = docHashes ?? <String, Map<String, String>>{},
        history = history ?? <BackupRecordMeta>[];

  Map<String, dynamic> toJson() => {
        'autoEnabled': autoEnabled,
        'lastBackupDate': lastBackupDate,
        'lastBackupAtMs': lastBackupAtMs,
        'lastBackupId': lastBackupId,
        'baseBackupId': baseBackupId,
        'docHashes': docHashes,
        'history': history.map((e) => e.toJson()).toList(),
      };

  factory BackupManifest.fromJson(Map<String, dynamic> m) {
    final rawHashes = (m['docHashes'] as Map<String, dynamic>?) ?? {};
    final parsedHashes = <String, Map<String, String>>{};
    rawHashes.forEach((col, mapVal) {
      if (mapVal is Map) {
        parsedHashes[col] = mapVal.map(
          (k, v) => MapEntry(k.toString(), v.toString()),
        );
      }
    });
    final rawHist = (m['history'] as List<dynamic>?) ?? <dynamic>[];
    return BackupManifest(
      autoEnabled: m['autoEnabled'] != false,
      lastBackupDate: (m['lastBackupDate'] ?? '').toString(),
      lastBackupAtMs: ((m['lastBackupAtMs'] ?? 0) as num).toInt(),
      lastBackupId: (m['lastBackupId'] ?? '').toString(),
      baseBackupId: (m['baseBackupId'] ?? '').toString(),
      docHashes: parsedHashes,
      history: rawHist
          .whereType<Map<String, dynamic>>()
          .map(BackupRecordMeta.fromJson)
          .toList(),
    );
  }
}

class RestoreSummary {
  int upsertedDocs = 0;
  int deletedDocs = 0;
  int filesReplayed = 0;
}

class AppBackupService {
  static const List<String> backedUpCollections = <String>[
    'departments',
    'categories',
    'users',
    'expenses',
    'app_config',
    'login_logs',
  ];

  static bool _autoRunInProgress = false;

  static Future<Directory> getBackupDirectory() async {
    Directory? baseDir;
    try {
      baseDir = await getExternalStorageDirectory();
    } catch (_) {}
    baseDir ??= await getApplicationDocumentsDirectory();
    final orgFolder = _sanitizeFilePart(OrganizationSession.currentOrgId);
    final dir = Directory('${baseDir.path}/RPAM_Backups/$orgFolder');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static dynamic _serializeValue(dynamic value) {
    if (value is Timestamp) {
      return {'__type': 'timestamp', 'ms': value.millisecondsSinceEpoch};
    }
    if (value is DateTime) {
      return {'__type': 'timestamp', 'ms': value.millisecondsSinceEpoch};
    }
    if (value is Map) {
      final out = <String, dynamic>{};
      final keys = value.keys.map((k) => k.toString()).toList()..sort();
      for (final k in keys) {
        out[k] = _serializeValue(value[k]);
      }
      return out;
    }
    if (value is List) {
      return value.map(_serializeValue).toList();
    }
    return value;
  }

  static dynamic _deserializeValue(dynamic value) {
    if (value is Map) {
      if (value['__type'] == 'timestamp' && value['ms'] is num) {
        return Timestamp.fromMillisecondsSinceEpoch(
            (value['ms'] as num).toInt());
      }
      final out = <String, dynamic>{};
      value.forEach((k, v) {
        out[k.toString()] = _deserializeValue(v);
      });
      return out;
    }
    if (value is List) {
      return value.map(_deserializeValue).toList();
    }
    return value;
  }

  static String _fingerprintDoc(Map<String, dynamic> serialized) {
    final raw = json.encode(serialized);
    int hash = 0x811c9dc5;
    for (int i = 0; i < raw.length; i++) {
      hash ^= raw.codeUnitAt(i);
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return '${raw.length}_${hash.toRadixString(16)}';
  }

  static Future<BackupManifest> loadManifest() async {
    try {
      final dir = await getBackupDirectory();
      final f = File('${dir.path}/backup_manifest.json');
      if (await f.exists()) {
        final decoded = json.decode(await f.readAsString());
        if (decoded is Map<String, dynamic>) {
          return BackupManifest.fromJson(decoded);
        }
      }
    } catch (_) {}
    return BackupManifest();
  }

  static Future<void> saveManifest(BackupManifest manifest) async {
    final dir = await getBackupDirectory();
    final f = File('${dir.path}/backup_manifest.json');
    await f.writeAsString(json.encode(manifest.toJson()), flush: true);
  }

  static Future<void> setAutoDailyEnabled(bool enabled) async {
    final manifest = await loadManifest();
    manifest.autoEnabled = enabled;
    await saveManifest(manifest);
  }

  static Future<BackupRecordMeta?> runAutoDailyBackupIfDue() async {
    if (_autoRunInProgress) return null;
    if (FirebaseAuth.instance.currentUser == null) return null;
    _autoRunInProgress = true;
    try {
      final manifest = await loadManifest();
      if (!manifest.autoEnabled) return null;
      final todayKey = DateFormat('yyyy-MM-dd').format(DateTime.now());
      if (manifest.lastBackupDate == todayKey) return null;
      return await createBackup(forceFull: false, trigger: 'auto');
    } catch (_) {
      return null;
    } finally {
      _autoRunInProgress = false;
    }
  }

  static Future<BackupRecordMeta> createBackup({
    required bool forceFull,
    String trigger = 'manual',
    void Function(String status)? onProgress,
  }) async {
    final manifest = await loadManifest();
    final dir = await getBackupDirectory();
    final now = DateTime.now();
    final dateKey = DateFormat('yyyy-MM-dd').format(now);
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(now);

    // Ensure a valid base FULL backup exists locally before creating an incremental delta
    bool baseExists = false;
    if (!forceFull && manifest.baseBackupId.isNotEmpty) {
      final baseMeta = manifest.history.where((h) => h.id == manifest.baseBackupId);
      if (baseMeta.isNotEmpty) {
        final baseFile = File('${dir.path}/${baseMeta.first.fileName}');
        baseExists = await baseFile.exists();
      }
    }
    final bool isFull = forceFull || !baseExists || manifest.docHashes.isEmpty;

    final String backupId = '${isFull ? 'FULL' : 'INC'}_$stamp';
    final String fileName = 'RPAM_Backup_$backupId.json';
    final String baseId = isFull ? backupId : manifest.baseBackupId;
    final String parentId = isFull ? '' : manifest.lastBackupId;

    final Map<String, Map<String, dynamic>> upserted = {};
    final Map<String, List<String>> deleted = {};
    final Map<String, Map<String, String>> newHashes = {};
    int upsertedCount = 0;
    int deletedCount = 0;
    int totalDocs = 0;

    final activeOrgId = OrganizationSession.currentOrgId;
    final db = FirebaseFirestore.instance;
    for (final col in backedUpCollections) {
      onProgress?.call('Backing up "$col"...');
      final snap = await db.collection(col).get();
      final prevColHashes = manifest.docHashes[col] ?? <String, String>{};
      final currentColHashes = <String, String>{};
      final colUpserts = <String, dynamic>{};

      for (final doc in snap.docs) {
        final rawData = doc.data();
        if (col != 'app_config' && !docMatchesOrg(rawData, activeOrgId)) {
          continue;
        }
        if (col == 'users' && rawData['role'] == 'super_admin') continue;
        totalDocs++;
        final serialized = _serializeValue(rawData) as Map<String, dynamic>;
        final fp = _fingerprintDoc(serialized);
        currentColHashes[doc.id] = fp;
        if (isFull || prevColHashes[doc.id] != fp) {
          colUpserts[doc.id] = serialized;
          upsertedCount++;
        }
      }

      final colDeleted = <String>[];
      if (!isFull) {
        for (final prevId in prevColHashes.keys) {
          if (!currentColHashes.containsKey(prevId)) {
            colDeleted.add(prevId);
            deletedCount++;
          }
        }
      }

      if (colUpserts.isNotEmpty) upserted[col] = colUpserts;
      if (colDeleted.isNotEmpty) deleted[col] = colDeleted;
      newHashes[col] = currentColHashes;
    }

    final payload = <String, dynamic>{
      'formatVersion': 1,
      'app': 'RPAM MANAGER',
      'orgId': activeOrgId,
      'orgName': OrganizationSession.orgName,
      'backupId': backupId,
      'type': isFull ? 'full' : 'incremental',
      'trigger': trigger,
      'dateKey': dateKey,
      'createdAtMs': now.millisecondsSinceEpoch,
      'createdBy': FirebaseAuth.instance.currentUser?.email ?? 'admin',
      'baseBackupId': baseId,
      'parentBackupId': parentId,
      'upsertedCount': upsertedCount,
      'deletedCount': deletedCount,
      'totalDocs': totalDocs,
      'upserted': upserted,
      'deleted': deleted,
    };

    onProgress?.call('Saving backup snapshot...');
    final encoded = json.encode(payload);
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(encoded, flush: true);
    final sizeBytes = await file.length();

    final meta = BackupRecordMeta(
      id: backupId,
      type: isFull ? 'full' : 'incremental',
      trigger: trigger,
      createdAtMs: now.millisecondsSinceEpoch,
      dateKey: dateKey,
      fileName: fileName,
      baseBackupId: baseId,
      parentBackupId: parentId,
      upsertedCount: upsertedCount,
      deletedCount: deletedCount,
      totalDocs: totalDocs,
      sizeBytes: sizeBytes,
    );

    manifest.lastBackupDate = dateKey;
    manifest.lastBackupAtMs = now.millisecondsSinceEpoch;
    manifest.lastBackupId = backupId;
    manifest.baseBackupId = baseId;
    manifest.docHashes = newHashes;
    manifest.history.add(meta);
    if (manifest.history.length > 60) {
      manifest.history = manifest.history.sublist(manifest.history.length - 60);
    }
    await saveManifest(manifest);

    // Sync metadata (+ compact payload when < 650 KB) to Firestore cloud backup log
    try {
      final cloudDoc = <String, dynamic>{
        ...meta.toJson(),
        'orgId': activeOrgId,
        'orgName': OrganizationSession.orgName,
        'createdBy': FirebaseAuth.instance.currentUser?.email ?? 'admin',
        'createdAt': FieldValue.serverTimestamp(),
        'hasCloudPayload': encoded.length < 650000,
        if (encoded.length < 650000) 'payloadJson': encoded,
      };
      await db.collection('app_backups').doc('${activeOrgId}_$backupId').set(cloudDoc);
    } catch (_) {}

    return meta;
  }

  static Future<void> _applyPayloadToFirestore(
    Map<String, dynamic> payload,
    RestoreSummary summary, {
    required bool applyDeletions,
    void Function(String status)? onProgress,
  }) async {
    final db = FirebaseFirestore.instance;
    final upserted = (payload['upserted'] as Map<String, dynamic>?) ?? {};
    final deleted = (payload['deleted'] as Map<String, dynamic>?) ?? {};

    final ops = <void Function(WriteBatch)>[];

    upserted.forEach((col, docsMap) {
      if (!backedUpCollections.contains(col) || docsMap is! Map) return;
      docsMap.forEach((docId, rawDoc) {
        if (rawDoc is! Map) return;
        final restoredMap = _deserializeValue(rawDoc) as Map<String, dynamic>;
        ops.add((batch) {
          batch.set(
            db.collection(col).doc(docId.toString()),
            restoredMap,
            SetOptions(merge: true),
          );
        });
        summary.upsertedDocs++;
      });
    });

    if (applyDeletions) {
      deleted.forEach((col, idsList) {
        if (!backedUpCollections.contains(col) || idsList is! List) return;
        for (final id in idsList) {
          ops.add((batch) {
            batch.delete(db.collection(col).doc(id.toString()));
          });
          summary.deletedDocs++;
        }
      });
    }

    for (int i = 0; i < ops.length; i += 400) {
      final end = (i + 400).clamp(0, ops.length);
      onProgress?.call('Restoring records ($end / ${ops.length})...');
      final batch = db.batch();
      for (int j = i; j < end; j++) {
        ops[j](batch);
      }
      await batch.commit();
    }
    summary.filesReplayed++;
  }

  static Future<RestoreSummary> restoreFromLocalHistory(
    BackupRecordMeta target, {
    required bool applyDeletions,
    void Function(String status)? onProgress,
  }) async {
    final manifest = await loadManifest();
    final dir = await getBackupDirectory();
    final summary = RestoreSummary();

    // Build chronological chain: base FULL + all INCREMENTAL backups up to target
    final List<BackupRecordMeta> chain = [];
    if (target.type == 'full') {
      chain.add(target);
    } else {
      final matching = manifest.history
          .where((h) =>
              h.baseBackupId == target.baseBackupId &&
              h.createdAtMs <= target.createdAtMs)
          .toList()
        ..sort((a, b) => a.createdAtMs.compareTo(b.createdAtMs));
      if (matching.isEmpty) {
        chain.add(target);
      } else {
        chain.addAll(matching);
      }
    }

    for (int i = 0; i < chain.length; i++) {
      final step = chain[i];
      onProgress?.call(
          'Replaying backup ${i + 1}/${chain.length} (${step.id})...');
      final f = File('${dir.path}/${step.fileName}');
      if (!await f.exists()) {
        throw Exception('Backup file missing: ${step.fileName}');
      }
      final payload = json.decode(await f.readAsString()) as Map<String, dynamic>;
      await _applyPayloadToFirestore(
        payload,
        summary,
        applyDeletions: applyDeletions,
        onProgress: onProgress,
      );
    }
    return summary;
  }

  static Future<RestoreSummary> restoreFromJsonString(
    String rawJson, {
    required bool applyDeletions,
    void Function(String status)? onProgress,
  }) async {
    final decoded = json.decode(rawJson);
    if (decoded is! Map<String, dynamic> || !decoded.containsKey('upserted')) {
      throw Exception('Invalid RPAM backup JSON file format.');
    }
    final summary = RestoreSummary();
    await _applyPayloadToFirestore(
      decoded,
      summary,
      applyDeletions: applyDeletions,
      onProgress: onProgress,
    );
    return summary;
  }

  static Future<File> getLocalBackupFile(BackupRecordMeta meta) async {
    final dir = await getBackupDirectory();
    return File('${dir.path}/${meta.fileName}');
  }

  static Future<void> deleteLocalBackup(BackupRecordMeta meta) async {
    final manifest = await loadManifest();
    final dir = await getBackupDirectory();
    final f = File('${dir.path}/${meta.fileName}');
    if (await f.exists()) {
      await f.delete();
    }
    manifest.history.removeWhere((h) => h.id == meta.id);
    if (manifest.baseBackupId == meta.id) {
      manifest.baseBackupId = '';
      manifest.docHashes.clear();
    }
    await saveManifest(manifest);
  }
}

// ==================== ADMIN BACKUP & RESTORE DASHBOARD TAB ====================
class AdminBackupRestoreTab extends StatefulWidget {
  const AdminBackupRestoreTab({super.key});

  @override
  State<AdminBackupRestoreTab> createState() => _AdminBackupRestoreTabState();
}

class _AdminBackupRestoreTabState extends State<AdminBackupRestoreTab> {
  BackupManifest? _manifest;
  bool _loading = true;
  bool _busy = false;
  String _statusText = '';

  @override
  void initState() {
    super.initState();
    _reloadManifest();
  }

  Future<void> _reloadManifest() async {
    final m = await AppBackupService.loadManifest();
    if (mounted) {
      setState(() {
        _manifest = m;
        _loading = false;
      });
    }
  }

  Future<void> _runManualBackup({required bool forceFull}) async {
    setState(() {
      _busy = true;
      _statusText = forceFull
          ? 'Starting full backup...'
          : 'Starting daily incremental backup...';
    });
    try {
      final meta = await AppBackupService.createBackup(
        forceFull: forceFull,
        trigger: 'manual',
        onProgress: (s) {
          if (mounted) setState(() => _statusText = s);
        },
      );
      await _reloadManifest();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${meta.type.toUpperCase()} backup saved (${meta.upsertedCount} changed/new, ${meta.deletedCount} deleted).',
            ),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Backup error: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _statusText = '';
        });
      }
    }
  }

  Future<bool?> _askRestoreModeDialog(String label) {
    bool applyDeletions = false;
    return showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.restore, color: Color(0xFF00695C)),
              SizedBox(width: 8),
              Expanded(child: Text('Restore Backup')),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Restore app data from "$label"?\n\nAll departments, categories, users, expenses, and settings in this snapshot will be restored to Firestore.',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 10),
              CheckboxListTile(
                value: applyDeletions,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                dense: true,
                title: const Text(
                  'Also replay deletions (Exact Point-in-Time)',
                  style: TextStyle(fontSize: 12.5),
                ),
                subtitle: const Text(
                  'Leave unchecked for Safe Merge Restore (keeps newer records).',
                  style: TextStyle(fontSize: 11),
                ),
                onChanged: (v) =>
                    setDialogState(() => applyDeletions = v ?? false),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, applyDeletions),
              icon: const Icon(Icons.restore, size: 17),
              label: const Text('Restore Now'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _restoreLocal(BackupRecordMeta meta) async {
    final applyDel = await _askRestoreModeDialog(meta.id);
    if (applyDel == null) return;
    setState(() {
      _busy = true;
      _statusText = 'Restoring ${meta.id}...';
    });
    try {
      final summary = await AppBackupService.restoreFromLocalHistory(
        meta,
        applyDeletions: applyDel,
        onProgress: (s) {
          if (mounted) setState(() => _statusText = s);
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Restore complete: ${summary.upsertedDocs} docs restored, ${summary.deletedDocs} deletions replayed (${summary.filesReplayed} snapshot(s)).',
            ),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Restore failed: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _statusText = '';
        });
      }
    }
  }

  Future<void> _restoreFromExternalFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final picked = result.files.first;
      Uint8List? bytes = picked.bytes;
      if (bytes == null && picked.path != null) {
        bytes = await File(picked.path!).readAsBytes();
      }
      if (bytes == null || bytes.isEmpty) return;

      final applyDel = await _askRestoreModeDialog(picked.name);
      if (applyDel == null) return;

      setState(() {
        _busy = true;
        _statusText = 'Restoring from ${picked.name}...';
      });
      final summary = await AppBackupService.restoreFromJsonString(
        utf8.decode(bytes),
        applyDeletions: applyDel,
        onProgress: (s) {
          if (mounted) setState(() => _statusText = s);
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'External restore complete: ${summary.upsertedDocs} docs restored.',
            ),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('File restore failed: $e'),
              backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _statusText = '';
        });
      }
    }
  }

  Future<void> _restoreCloudDoc(DocumentSnapshot doc) async {
    final d = doc.data() as ExpenseRecord;
    final payloadJson = (d['payloadJson'] ?? '').toString();
    if (payloadJson.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'This backup exceeds cloud inline limit; restore from local or exported .json file.'),
        ),
      );
      return;
    }
    final applyDel = await _askRestoreModeDialog(doc.id);
    if (applyDel == null) return;
    setState(() {
      _busy = true;
      _statusText = 'Restoring cloud snapshot ${doc.id}...';
    });
    try {
      final summary = await AppBackupService.restoreFromJsonString(
        payloadJson,
        applyDeletions: applyDel,
        onProgress: (s) {
          if (mounted) setState(() => _statusText = s);
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Cloud restore complete: ${summary.upsertedDocs} docs restored.',
            ),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Cloud restore error: $e'),
              backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _statusText = '';
        });
      }
    }
  }

  Future<void> _shareBackup(BackupRecordMeta meta) async {
    try {
      final file = await AppBackupService.getLocalBackupFile(meta);
      if (!await file.exists()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Backup file not found on device.')),
          );
        }
        return;
      }
      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'RPAM MANAGER Backup (${meta.id})',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Share error: $e')),
        );
      }
    }
  }

  String _formatKb(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _manifest == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final manifest = _manifest!;
    final history = manifest.history.reversed.toList();
    final lastTimeStr = manifest.lastBackupAtMs > 0
        ? DateFormat('dd MMM yyyy, hh:mm a')
            .format(DateTime.fromMillisecondsSinceEpoch(manifest.lastBackupAtMs))
        : 'No backup created yet';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            color: const Color(0xFFE0F2F1),
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const CircleAvatar(
                        backgroundColor: Color(0xFF00695C),
                        child: Icon(Icons.backup_rounded, color: Colors.white),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Daily Incremental Backup & Restore',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                            Text(
                              'Last Backup: $lastTimeStr',
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.black54),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 18),
                  SwitchListTile(
                    value: manifest.autoEnabled,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      'Automatic Daily Incremental Backup',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Runs automatically once per day when Admin opens the app (only backs up changed records).',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    onChanged: _busy
                        ? null
                        : (v) async {
                            await AppBackupService.setAutoDailyEnabled(v);
                            await _reloadManifest();
                          },
                  ),
                ],
              ),
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _statusText.isEmpty ? 'Working...' : _statusText,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const LinearProgressIndicator(),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed:
                      _busy ? null : () => _runManualBackup(forceFull: false),
                  icon: const Icon(Icons.bolt_rounded, size: 18),
                  label: const Text('Incremental Backup',
                      overflow: TextOverflow.ellipsis),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed:
                      _busy ? null : () => _runManualBackup(forceFull: true),
                  icon: const Icon(Icons.save_alt_rounded, size: 18),
                  label: const Text('Full Backup',
                      overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _restoreFromExternalFile,
            icon: const Icon(Icons.folder_open_rounded),
            label: const Text('Restore from External Backup File (.json)'),
          ),
          const SizedBox(height: 14),
          Text(
            'Local Backup Snapshots (${history.length})',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          if (history.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(18),
                child: Center(
                  child: Text(
                    'No local backup snapshots yet. Tap "Incremental Backup" or "Full Backup" to create your first restore point.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            )
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: history.length,
              itemBuilder: (context, i) {
                final m = history[i];
                final isFull = m.type == 'full';
                final dt = DateFormat('dd MMM yyyy, hh:mm a')
                    .format(DateTime.fromMillisecondsSinceEpoch(m.createdAtMs));
                return Card(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: isFull
                                    ? Colors.blue.shade100
                                    : Colors.green.shade100,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                isFull ? 'FULL' : 'INCREMENTAL',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: isFull
                                      ? Colors.blue.shade900
                                      : Colors.green.shade900,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.grey.shade200,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                m.trigger.toUpperCase(),
                                style: const TextStyle(
                                    fontSize: 9.5, fontWeight: FontWeight.w600),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              _formatKb(m.sizeBytes),
                              style: const TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          dt,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 13.5),
                        ),
                        Text(
                          '+${m.upsertedCount} saved • -${m.deletedCount} deleted • Total DB docs: ${m.totalDocs}',
                          style: const TextStyle(
                              fontSize: 11.5, color: Colors.black54),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          children: [
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                              ),
                              onPressed: _busy ? null : () => _restoreLocal(m),
                              icon: const Icon(Icons.restore, size: 16),
                              label: const Text('Restore',
                                  style: TextStyle(fontSize: 12)),
                            ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                              ),
                              onPressed: _busy ? null : () => _shareBackup(m),
                              icon: const Icon(Icons.share, size: 16),
                              label: const Text('Export / Share',
                                  style: TextStyle(fontSize: 12)),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  color: Colors.red, size: 20),
                              tooltip: 'Delete Snapshot',
                              onPressed: _busy
                                  ? null
                                  : () async {
                                      await AppBackupService.deleteLocalBackup(
                                          m);
                                      await _reloadManifest();
                                    },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 14),
          const Text(
            'Cloud Backup Snapshots (Cross-Device Recovery)',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('app_backups')
                .orderBy('createdAtMs', descending: true)
                .limit(15)
                .snapshots(),
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final docs = snap.data!.docs
                  .where((doc) => docMatchesOrg(
                      doc.data() as ExpenseRecord,
                      OrganizationSession.currentOrgId))
                  .toList();
              if (docs.isEmpty) {
                return const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No cloud backups recorded yet.'),
                  ),
                );
              }
              return ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: docs.length,
                itemBuilder: (context, i) {
                  final doc = docs[i];
                  final d = doc.data() as ExpenseRecord;
                  final ms = ((d['createdAtMs'] ?? 0) as num).toInt();
                  final dt = ms > 0
                      ? DateFormat('dd MMM yyyy, hh:mm a')
                          .format(DateTime.fromMillisecondsSinceEpoch(ms))
                      : '';
                  final hasPayload = d['hasCloudPayload'] == true;
                  return Card(
                    margin: const EdgeInsets.symmetric(vertical: 3),
                    child: ListTile(
                      dense: true,
                      leading: Icon(
                        hasPayload
                            ? Icons.cloud_done_rounded
                            : Icons.cloud_outlined,
                        color: hasPayload
                            ? const Color(0xFF1B5E20)
                            : Colors.grey,
                      ),
                      title: Text(
                        '${(d['type'] ?? '').toString().toUpperCase()} • $dt',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        '+${d['upsertedCount'] ?? 0} saved • -${d['deletedCount'] ?? 0} deleted • ${_formatKb(((d['sizeBytes'] ?? 0) as num).toInt())} • ${(d['trigger'] ?? '').toString().toUpperCase()}',
                      ),
                      trailing: hasPayload
                          ? TextButton(
                              onPressed:
                                  _busy ? null : () => _restoreCloudDoc(doc),
                              child: const Text('Restore'),
                            )
                          : const Text('Local Only',
                              style:
                                  TextStyle(fontSize: 11, color: Colors.grey)),
                    ),
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}


// ==================== SUPER ADMIN CONSOLE (MULTI-COLLEGE SAAS) ====================
class SuperAdminHomeScreen extends StatefulWidget {
  final ExpenseRecord superAdminData;
  const SuperAdminHomeScreen({super.key, required this.superAdminData});

  @override
  State<SuperAdminHomeScreen> createState() => _SuperAdminHomeScreenState();
}

class _SuperAdminHomeScreenState extends State<SuperAdminHomeScreen> {
  int _tabIndex = 0;
  String _searchQuery = '';
  String _statusFilter = 'All';
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    unawaited(ensureDefaultOrganizationExists());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _logout() async {
    OrganizationSession.resetToDefault();
    await FirebaseAuth.instance.signOut();
  }

  String _generateOrgId(String collegeName) {
    final slug = collegeName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final prefix = slug.isEmpty
        ? 'college'
        : (slug.length > 22 ? slug.substring(0, 22) : slug);
    final suffix = DateTime.now().millisecondsSinceEpoch.toString().substring(7);
    return '${prefix}_$suffix';
  }

  String _defaultShortName(String collegeName) {
    final words = collegeName
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return 'COLLEGE MANAGER';
    final initials = words
        .take(4)
        .map((w) => w[0].toUpperCase())
        .join();
    return '$initials MANAGER';
  }

  Future<bool> _createCollegeAdminAccount({
    required String orgId,
    required String orgName,
    required String adminName,
    required String email,
    required String password,
  }) async {
    FirebaseApp? tempApp;
    try {
      tempApp = await Firebase.initializeApp(
        name: 'TempSuperAdminCreate_${DateTime.now().millisecondsSinceEpoch}',
        options: Firebase.app().options,
      );
      final cred = await FirebaseAuth.instanceFor(app: tempApp)
          .createUserWithEmailAndPassword(
        email: email.trim(),
        password: password.trim(),
      );
      final newUid = cred.user!.uid;

      await FirebaseFirestore.instance.collection('users').doc(newUid).set({
        'name': adminName.trim(),
        'email': email.trim(),
        'role': 'admin',
        'department': 'Admin Office',
        'orgId': orgId,
        'createdBySuperAdmin': true,
        'createdAt': FieldValue.serverTimestamp(),
      });

      final existingDepts = await FirebaseFirestore.instance
          .collection('departments')
          .where('name', isEqualTo: 'Admin Office')
          .get();
      final hasAdminOffice = existingDepts.docs.any(
        (d) => docMatchesOrg(d.data(), orgId),
      );
      if (!hasAdminOffice) {
        await FirebaseFirestore.instance.collection('departments').add({
          'name': 'Admin Office',
          'orgId': orgId,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }

      await FirebaseFirestore.instance
          .collection('organizations')
          .doc(orgId)
          .set({
        'adminCreated': true,
        'adminEmail': email.trim(),
        'adminName': adminName.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await tempApp.delete();
      tempApp = null;
      return true;
    } catch (e) {
      if (tempApp != null) {
        try {
          await tempApp.delete();
        } catch (_) {}
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to create admin for $orgName: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return false;
    }
  }

  Future<void> _openCollegeAdminDashboard(
    String orgId,
    Map<String, dynamic> orgData,
  ) async {
    final orgName = (orgData['name'] ?? orgId).toString();
    bool hasAdmin = orgData['adminCreated'] == true;
    if (!hasAdmin) {
      try {
        final adminSnap = await FirebaseFirestore.instance
            .collection('users')
            .where('role', isEqualTo: 'admin')
            .get();
        hasAdmin = adminSnap.docs.any((d) => docMatchesOrg(d.data(), orgId));
        if (hasAdmin) {
          await FirebaseFirestore.instance
              .collection('organizations')
              .doc(orgId)
              .set({'adminCreated': true}, SetOptions(merge: true));
        }
      } catch (_) {}
    }

    if (!mounted) return;

    if (!hasAdmin) {
      final created = await _showCreateFirstAdminDialog(
        orgId: orgId,
        orgName: orgName,
        isFirstAdmin: true,
      );
      if (created != true || !mounted) return;
      final refreshed = await FirebaseFirestore.instance
          .collection('organizations')
          .doc(orgId)
          .get();
      if (refreshed.exists && refreshed.data() != null) {
        orgData = <String, dynamic>{...refreshed.data()!, 'orgId': orgId};
      }
    }

    OrganizationSession.set(orgId, orgData);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AdminHomeScreen(
          adminData: <String, dynamic>{
            ...widget.superAdminData,
            'orgId': orgId,
          },
          orgId: orgId,
          orgData: orgData,
          isSuperAdminMode: true,
        ),
      ),
    );
  }

  Future<bool?> _showCreateFirstAdminDialog({
    required String orgId,
    required String orgName,
    bool isFirstAdmin = false,
  }) async {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    bool saving = false;
    bool obscure = true;

    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.admin_panel_settings_rounded,
                  color: Color(0xFF1B5E20)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isFirstAdmin
                      ? 'Create First College Admin'
                      : 'Add College Admin',
                  style: const TextStyle(fontSize: 17),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    isFirstAdmin
                        ? 'Organization: $orgName\nCreate the first College Admin account. Inside that Admin account, all college users (Employees & Accountants), departments, and expenses will be created.'
                        : 'Add an Admin account for $orgName.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF1B5E20),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Admin Full Name *',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Admin Login Email ID *',
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    labelText: 'Initial Password (min 6 chars) *',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      icon: Icon(
                          obscure ? Icons.visibility : Icons.visibility_off),
                      onPressed: () => setS(() => obscure = !obscure),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF1B5E20),
              ),
              onPressed: saving
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      final email = emailCtrl.text.trim();
                      final pass = passCtrl.text.trim();
                      if (name.isEmpty ||
                          !email.contains('@') ||
                          pass.length < 6) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Please enter a valid Admin Name, Email ID, and Password (at least 6 characters).',
                            ),
                            backgroundColor: Colors.red,
                          ),
                        );
                        return;
                      }
                      setS(() => saving = true);
                      final ok = await _createCollegeAdminAccount(
                        orgId: orgId,
                        orgName: orgName,
                        adminName: name,
                        email: email,
                        password: pass,
                      );
                      setS(() => saving = false);
                      if (ok && ctx.mounted) {
                        Navigator.pop(ctx, true);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'College Admin created ($email). Opening organization dashboard...',
                              ),
                              backgroundColor: Colors.green,
                            ),
                          );
                        }
                      }
                    },
              icon: saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.check_circle_outline),
              label: Text(saving ? 'Creating...' : 'Create Admin'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddOrEditCollegeDialog({
    String? existingOrgId,
    Map<String, dynamic>? existingData,
  }) async {
    final isEdit = existingOrgId != null && existingData != null;
    final nameCtrl =
        TextEditingController(text: (existingData?['name'] ?? '').toString());
    final shortCtrl = TextEditingController(
        text: (existingData?['shortName'] ?? '').toString());
    final trustCtrl = TextEditingController(
        text: (existingData?['trustName'] ?? '').toString());
    final addrCtrl = TextEditingController(
        text: (existingData?['address'] ?? '').toString());
    final contactCtrl = TextEditingController(
        text: (existingData?['contact'] ?? '').toString());
    final emailCtrl =
        TextEditingController(text: (existingData?['email'] ?? '').toString());
    final affiliationCtrl = TextEditingController(
        text: (existingData?['affiliation'] ?? '').toString());
    final refCtrl =
        TextEditingController(text: (existingData?['refNo'] ?? '').toString());

    String logoUrl = (existingData?['logoUrl'] ?? '').toString();
    String initialPlan = 'trial';
    bool createAdminNow = !isEdit;
    final adminNameCtrl = TextEditingController();
    final adminEmailCtrl = TextEditingController();
    final adminPassCtrl = TextEditingController();
    bool uploadingLogo = false;
    bool saving = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Row(
            children: [
              Icon(
                isEdit
                    ? Icons.edit_note_rounded
                    : Icons.add_business_rounded,
                color: const Color(0xFF1B5E20),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isEdit ? 'Edit College Details' : 'Register New College',
                  style: const TextStyle(fontSize: 17),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'College / Organization Full Name *',
                      prefixIcon: Icon(Icons.account_balance_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: shortCtrl,
                    decoration: const InputDecoration(
                      labelText: 'App Display Title (e.g. ABC MANAGER)',
                      prefixIcon: Icon(Icons.badge_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: trustCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Trust / Society Name (Letterhead)',
                      prefixIcon: Icon(Icons.groups_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: addrCtrl,
                    decoration: const InputDecoration(
                      labelText: 'College Address',
                      prefixIcon: Icon(Icons.location_on_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: contactCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Phone / Mobile Contact',
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Official Email / Website',
                      prefixIcon: Icon(Icons.language_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: affiliationCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Affiliation / Recognition Line',
                      prefixIcon: Icon(Icons.verified_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: refCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Letterhead Ref No Prefix',
                      prefixIcon: Icon(Icons.tag_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (logoUrl.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: ClipOval(
                            child: Image.network(
                              logoUrl,
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) =>
                                  const Icon(Icons.account_balance, size: 36),
                            ),
                          ),
                        ),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: uploadingLogo
                              ? null
                              : () async {
                                  final picker = ImagePicker();
                                  final picked = await picker.pickImage(
                                    source: ImageSource.gallery,
                                    imageQuality: 85,
                                  );
                                  if (picked == null) return;
                                  setS(() => uploadingLogo = true);
                                  final uploaded = await compressAndUploadImage(
                                    File(picked.path),
                                    prefix: 'org_logo',
                                    maxDim: 512,
                                  );
                                  setS(() {
                                    uploadingLogo = false;
                                    if (uploaded != null) logoUrl = uploaded;
                                  });
                                },
                          icon: uploadingLogo
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2),
                                )
                              : const Icon(Icons.image_outlined),
                          label: Text(
                            uploadingLogo
                                ? 'Uploading Logo...'
                                : (logoUrl.isEmpty
                                    ? 'Upload College Logo (Optional)'
                                    : 'Change College Logo'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!isEdit) ...[
                    const Divider(height: 24),
                    const Text(
                      'Initial Subscription Package',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                        color: Color(0xFF1B5E20),
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: initialPlan,
                      decoration: const InputDecoration(
                        labelText: 'Select Plan',
                        prefixIcon: Icon(Icons.workspace_premium_outlined),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'trial',
                          child: Text('1-Day Free Trial (Recommended First)'),
                        ),
                        DropdownMenuItem(
                          value: 'yearly',
                          child: Text('Yearly Package (365 Days)'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setS(() => initialPlan = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: createAdminNow,
                      onChanged: (v) => setS(() => createAdminNow = v ?? false),
                      title: const Text(
                        'Create First College Admin Now',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 13.5),
                      ),
                      subtitle: const Text(
                        'Uncheck to create the first Admin later when opening this college.',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                    if (createAdminNow) ...[
                      TextField(
                        controller: adminNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'First Admin Full Name *',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: adminEmailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'First Admin Email ID *',
                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: adminPassCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'First Admin Password (min 6 chars) *',
                          prefixIcon: Icon(Icons.lock_outline),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF1B5E20),
              ),
              onPressed: saving
                  ? null
                  : () async {
                      final collegeName = nameCtrl.text.trim();
                      if (collegeName.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Please enter the College Name.'),
                            backgroundColor: Colors.red,
                          ),
                        );
                        return;
                      }
                      if (!isEdit && createAdminNow) {
                        if (adminNameCtrl.text.trim().isEmpty ||
                            !adminEmailCtrl.text.trim().contains('@') ||
                            adminPassCtrl.text.trim().length < 6) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Please enter valid First Admin Name, Email ID, and Password (min 6 chars).',
                              ),
                              backgroundColor: Colors.red,
                            ),
                          );
                          return;
                        }
                      }

                      setS(() => saving = true);
                      try {
                        final orgId = isEdit
                            ? existingOrgId
                            : _generateOrgId(collegeName);
                        final shortName = shortCtrl.text.trim().isNotEmpty
                            ? shortCtrl.text.trim()
                            : _defaultShortName(collegeName);
                        final now = DateTime.now();

                        final payload = <String, dynamic>{
                          'orgId': orgId,
                          'name': collegeName,
                          'shortName': shortName,
                          'trustName': trustCtrl.text.trim(),
                          'address': addrCtrl.text.trim(),
                          'contact': contactCtrl.text.trim(),
                          'email': emailCtrl.text.trim(),
                          'affiliation': affiliationCtrl.text.trim(),
                          'refNo': refCtrl.text.trim(),
                          'logoUrl': logoUrl,
                          'updatedAt': FieldValue.serverTimestamp(),
                        };

                        if (!isEdit) {
                          final expiry = initialPlan == 'yearly'
                              ? now.add(const Duration(days: 365))
                              : now.add(const Duration(days: 1));
                          payload.addAll({
                            'planType': initialPlan,
                            'isActive': true,
                            'adminCreated': false,
                            'trialStartedAt': Timestamp.fromDate(now),
                            'subscriptionStartsAt': Timestamp.fromDate(now),
                            'subscriptionExpiresAt': Timestamp.fromDate(expiry),
                            'createdAt': FieldValue.serverTimestamp(),
                          });
                        }

                        await FirebaseFirestore.instance
                            .collection('organizations')
                            .doc(orgId)
                            .set(payload, SetOptions(merge: true));

                        if (!isEdit && createAdminNow) {
                          await _createCollegeAdminAccount(
                            orgId: orgId,
                            orgName: collegeName,
                            adminName: adminNameCtrl.text.trim(),
                            email: adminEmailCtrl.text.trim(),
                            password: adminPassCtrl.text.trim(),
                          );
                        }

                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                isEdit
                                    ? 'College details updated.'
                                    : 'College "$collegeName" registered (${initialPlan == 'trial' ? '1-Day Free Trial' : 'Yearly Package'})!',
                              ),
                              backgroundColor: Colors.green,
                            ),
                          );
                        }
                      } catch (e) {
                        setS(() => saving = false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Failed to save college: $e'),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }
                      }
                    },
              icon: saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(
                  saving ? 'Saving...' : (isEdit ? 'Save Changes' : 'Register')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _renewYearlyPackage(
    String orgId,
    Map<String, dynamic> orgData,
  ) async {
    final now = DateTime.now();
    final sub = SubscriptionStatus.fromOrgData(orgData);
    final baseDate =
        (sub.expiresAt != null && sub.expiresAt!.isAfter(now))
            ? sub.expiresAt!
            : now;
    final newExpiry = baseDate.add(const Duration(days: 365));

    await FirebaseFirestore.instance
        .collection('organizations')
        .doc(orgId)
        .set({
      'planType': 'yearly',
      'isActive': true,
      'subscriptionStartsAt': Timestamp.fromDate(now),
      'subscriptionExpiresAt': Timestamp.fromDate(newExpiry),
      'lastRenewedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Yearly Package activated for ${orgData['name']} until ${DateFormat('dd MMM yyyy').format(newExpiry)}!',
          ),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  Future<void> _showSubscriptionDialog(
    String orgId,
    Map<String, dynamic> orgData,
  ) async {
    final orgName = (orgData['name'] ?? orgId).toString();
    final sub = SubscriptionStatus.fromOrgData(orgData);
    final customDaysCtrl = TextEditingController(text: '10');
    bool busy = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.workspace_premium_rounded,
                  color: Color(0xFF1B5E20)),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Manage Subscription',
                  style: TextStyle(fontSize: 17),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  orgName,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 14.5),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: sub.isExpired
                        ? Colors.red.shade50
                        : (sub.showCountdownWarning
                            ? Colors.orange.shade50
                            : Colors.green.shade50),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: sub.isExpired
                          ? Colors.red.shade300
                          : (sub.showCountdownWarning
                              ? Colors.orange.shade300
                              : Colors.green.shade300),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Status: ${sub.shortBadge}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: sub.isExpired
                              ? Colors.red.shade800
                              : (sub.showCountdownWarning
                                  ? Colors.orange.shade900
                                  : Colors.green.shade900),
                        ),
                      ),
                      if (sub.expiresAt != null)
                        Text(
                          'Expires: ${DateFormat('dd MMM yyyy, hh:mm a').format(sub.expiresAt!)}',
                          style: const TextStyle(fontSize: 12),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF1B5E20),
                    ),
                    onPressed: busy
                        ? null
                        : () async {
                            setS(() => busy = true);
                            await _renewYearlyPackage(orgId, orgData);
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                    icon: const Icon(Icons.verified_rounded),
                    label: const Text('Activate / Renew Yearly (+365 Days)'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () async {
                            setS(() => busy = true);
                            final now = DateTime.now();
                            await FirebaseFirestore.instance
                                .collection('organizations')
                                .doc(orgId)
                                .set({
                              'planType': 'trial',
                              'isActive': true,
                              'trialStartedAt': Timestamp.fromDate(now),
                              'subscriptionExpiresAt': Timestamp.fromDate(
                                  now.add(const Duration(days: 1))),
                              'updatedAt': FieldValue.serverTimestamp(),
                            }, SetOptions(merge: true));
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                      '1-Day Free Trial started for $orgName.'),
                                  backgroundColor: Colors.orange.shade800,
                                ),
                              );
                            }
                          },
                    icon: const Icon(Icons.hourglass_top_rounded),
                    label: const Text('Start / Reset 1-Day Free Trial'),
                  ),
                ),
                const Divider(height: 22),
                const Text(
                  'Set Custom Days Remaining',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: customDaysCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: 'Days (e.g. 10, 5, 365)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: busy
                          ? null
                          : () async {
                              final days =
                                  int.tryParse(customDaysCtrl.text.trim());
                              if (days == null || days < 0) return;
                              setS(() => busy = true);
                              final now = DateTime.now();
                              final target = days == 0
                                  ? now.subtract(const Duration(minutes: 1))
                                  : now.add(Duration(days: days));
                              await FirebaseFirestore.instance
                                  .collection('organizations')
                                  .doc(orgId)
                                  .set({
                                'planType': days <= 1 ? 'trial' : 'yearly',
                                'isActive': true,
                                'subscriptionExpiresAt':
                                    Timestamp.fromDate(target),
                                'updatedAt': FieldValue.serverTimestamp(),
                              }, SetOptions(merge: true));
                              if (ctx.mounted) Navigator.pop(ctx);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(days == 0
                                        ? 'Marked $orgName as expired.'
                                        : 'Updated $orgName expiry to $days day(s) from now.'),
                                    backgroundColor: const Color(0xFF1B5E20),
                                  ),
                                );
                              }
                            },
                      child: const Text('Apply'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor:
                          sub.isActive ? Colors.red : Colors.green.shade800,
                    ),
                    onPressed: busy
                        ? null
                        : () async {
                            setS(() => busy = true);
                            await FirebaseFirestore.instance
                                .collection('organizations')
                                .doc(orgId)
                                .set({
                              'isActive': !sub.isActive,
                              'updatedAt': FieldValue.serverTimestamp(),
                            }, SetOptions(merge: true));
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                    icon: Icon(sub.isActive
                        ? Icons.block_rounded
                        : Icons.check_circle_outline),
                    label: Text(sub.isActive
                        ? 'Suspend Organization Access'
                        : 'Reactivate Organization Access'),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatPill(String label, int count, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          children: [
            Text(
              '$count',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 17,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCollegeLogoAvatar(String logoUrl) {
    if (logoUrl.isNotEmpty) {
      return ClipOval(
        child: Image.network(
          logoUrl,
          width: 46,
          height: 46,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const CircleAvatar(
            radius: 23,
            backgroundColor: Color(0xFFE8F5E9),
            child: Icon(Icons.account_balance_rounded,
                color: Color(0xFF1B5E20)),
          ),
        ),
      );
    }
    return const CircleAvatar(
      radius: 23,
      backgroundColor: Color(0xFFE8F5E9),
      child: Icon(Icons.account_balance_rounded, color: Color(0xFF1B5E20)),
    );
  }

  Widget _buildCollegesTab(List<Map<String, dynamic>> orgs) {
    int yearlyCount = 0;
    int trialCount = 0;
    int expiringCount = 0;
    int expiredCount = 0;

    for (final o in orgs) {
      final sub = SubscriptionStatus.fromOrgData(o);
      if (sub.isExpired) {
        expiredCount++;
      } else {
        if (sub.planType == 'trial') {
          trialCount++;
        } else {
          yearlyCount++;
        }
        if (sub.showCountdownWarning) expiringCount++;
      }
    }

    final q = _searchQuery.trim().toLowerCase();
    final filtered = orgs.where((o) {
      final sub = SubscriptionStatus.fromOrgData(o);
      if (_statusFilter == 'Trial' && (sub.isExpired || sub.planType != 'trial')) {
        return false;
      }
      if (_statusFilter == 'Yearly' &&
          (sub.isExpired || sub.planType != 'yearly')) {
        return false;
      }
      if (_statusFilter == 'Expiring <=10d' && !sub.showCountdownWarning) {
        return false;
      }
      if (_statusFilter == 'Expired' && !sub.isExpired) {
        return false;
      }
      if (q.isEmpty) return true;
      final hay =
          '${o['name'] ?? ''} ${o['shortName'] ?? ''} ${o['adminEmail'] ?? ''} ${o['address'] ?? ''}'
              .toLowerCase();
      return hay.contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Row(
            children: [
              _buildStatPill('Colleges', orgs.length, const Color(0xFF1B5E20)),
              const SizedBox(width: 6),
              _buildStatPill('Yearly', yearlyCount, Colors.teal.shade700),
              const SizedBox(width: 6),
              _buildStatPill('1-Day Trial', trialCount, Colors.blue.shade700),
              const SizedBox(width: 6),
              _buildStatPill('<=10d Alert', expiringCount, Colors.orange.shade800),
              const SizedBox(width: 6),
              _buildStatPill('Expired', expiredCount, Colors.red.shade700),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Search college, admin email...',
                    prefixIcon: const Icon(Icons.search, size: 18),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String>(
                  value: _statusFilter,
                  isDense: true,
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All')),
                    DropdownMenuItem(value: 'Trial', child: Text('1-Day Trial')),
                    DropdownMenuItem(value: 'Yearly', child: Text('Yearly')),
                    DropdownMenuItem(
                        value: 'Expiring <=10d', child: Text('<=10d Alert')),
                    DropdownMenuItem(value: 'Expired', child: Text('Expired')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _statusFilter = v);
                  },
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(
                  child: Text(
                    'No matching colleges found.\nTap "+ Add College" to register one.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 84),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final org = filtered[index];
                    final orgId = org['orgId'].toString();
                    final orgName = (org['name'] ?? orgId).toString();
                    final shortName =
                        (org['shortName'] ?? 'RPAM MANAGER').toString();
                    final logoUrl = (org['logoUrl'] ?? '').toString();
                    final adminCreated = org['adminCreated'] == true;
                    final adminEmail = (org['adminEmail'] ?? '').toString();
                    final sub = SubscriptionStatus.fromOrgData(org);

                    final badgeColor = sub.isExpired
                        ? Colors.red.shade700
                        : (sub.showCountdownWarning
                            ? Colors.orange.shade800
                            : const Color(0xFF1B5E20));

                    return Card(
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      elevation: 2,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: badgeColor.withValues(alpha: 0.28),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildCollegeLogoAvatar(logoUrl),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        orgName,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14.5,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Title: $shortName • ID: $orgId',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: Colors.grey.shade700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Edit College Details',
                                  icon: const Icon(Icons.edit_outlined,
                                      size: 20),
                                  onPressed: () => _showAddOrEditCollegeDialog(
                                    existingOrgId: orgId,
                                    existingData: org,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: badgeColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                        color:
                                            badgeColor.withValues(alpha: 0.5)),
                                  ),
                                  child: Text(
                                    sub.shortBadge,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: badgeColor,
                                    ),
                                  ),
                                ),
                                if (sub.expiresAt != null)
                                  Text(
                                    'Valid till: ${DateFormat('dd MMM yyyy').format(sub.expiresAt!)}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: Colors.grey.shade700,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Icon(
                                  adminCreated
                                      ? Icons.verified_user_rounded
                                      : Icons.warning_amber_rounded,
                                  size: 16,
                                  color: adminCreated
                                      ? Colors.green.shade700
                                      : Colors.orange.shade800,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    adminCreated
                                        ? (adminEmail.isNotEmpty
                                            ? 'College Admin: $adminEmail'
                                            : 'College Admin Active')
                                        : 'No College Admin created yet — tap below to create first Admin',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: adminCreated
                                          ? Colors.green.shade800
                                          : Colors.orange.shade900,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 18),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF1B5E20),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 8),
                                  ),
                                  onPressed: () =>
                                      _openCollegeAdminDashboard(orgId, org),
                                  icon: Icon(
                                    adminCreated
                                        ? Icons.login_rounded
                                        : Icons.person_add_alt_1_rounded,
                                    size: 17,
                                  ),
                                  label: Text(
                                    adminCreated
                                        ? 'Open College Panel'
                                        : 'Create First Admin & Open',
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                  ),
                                  onPressed: () => _showCreateFirstAdminDialog(
                                    orgId: orgId,
                                    orgName: orgName,
                                    isFirstAdmin: !adminCreated,
                                  ),
                                  icon: const Icon(
                                      Icons.admin_panel_settings_outlined,
                                      size: 17),
                                  label: const Text('Add Admin',
                                      style: TextStyle(fontSize: 12.5)),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.deepOrange.shade700,
                                    side: BorderSide(
                                        color: Colors.deepOrange.shade300),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                  ),
                                  onPressed: () =>
                                      _showSubscriptionDialog(orgId, org),
                                  icon: const Icon(
                                      Icons.workspace_premium_outlined,
                                      size: 17),
                                  label: const Text('Subscription',
                                      style: TextStyle(fontSize: 12.5)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSubscriptionsTab(List<Map<String, dynamic>> orgs) {
    final sorted = List<Map<String, dynamic>>.from(orgs);
    sorted.sort((a, b) {
      final sa = SubscriptionStatus.fromOrgData(a);
      final sb = SubscriptionStatus.fromOrgData(b);
      final da = sa.isExpired ? -1 : sa.daysRemaining;
      final db = sb.isExpired ? -1 : sb.daysRemaining;
      return da.compareTo(db);
    });

    if (sorted.isEmpty) {
      return const Center(
        child: Text('No organizations registered yet.'),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
      itemCount: sorted.length,
      itemBuilder: (context, index) {
        final org = sorted[index];
        final orgId = org['orgId'].toString();
        final orgName = (org['name'] ?? orgId).toString();
        final sub = SubscriptionStatus.fromOrgData(org);
        final accent = sub.isExpired
            ? Colors.red.shade700
            : (sub.showCountdownWarning
                ? Colors.orange.shade800
                : const Color(0xFF1B5E20));

        return Card(
          margin: const EdgeInsets.symmetric(vertical: 6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: accent.withValues(alpha: 0.35)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      sub.isExpired
                          ? Icons.error_outline_rounded
                          : (sub.showCountdownWarning
                              ? Icons.timer_outlined
                              : Icons.verified_rounded),
                      color: accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        orgName,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        sub.shortBadge,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: accent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  sub.isExpired || sub.showCountdownWarning
                      ? sub.countdownHeadline
                      : 'Active Yearly Subscription (${sub.daysRemaining} days remaining).',
                  style: TextStyle(
                    fontSize: 12,
                    color: accent,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (sub.expiresAt != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Expiry Date: ${DateFormat('dd MMM yyyy, hh:mm a').format(sub.expiresAt!)}',
                    style:
                        TextStyle(fontSize: 11.5, color: Colors.grey.shade700),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF1B5E20),
                        ),
                        onPressed: () => _renewYearlyPackage(orgId, org),
                        icon: const Icon(Icons.autorenew_rounded, size: 18),
                        label: const Text('Renew Yearly (+1 Yr)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () => _showSubscriptionDialog(orgId, org),
                      child: const Text('Options'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final superName =
        (widget.superAdminData['name'] ?? 'Super Admin').toString();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF1B5E20),
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Super Admin Console',
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold),
            ),
            Text(
              'Multi-College SaaS • $superName',
              style: const TextStyle(fontSize: 11.5, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Register New College',
            icon: const Icon(Icons.add_business_rounded),
            onPressed: () => _showAddOrEditCollegeDialog(),
          ),
          IconButton(
            tooltip: 'Logout',
            icon: const Icon(Icons.logout_rounded),
            onPressed: _logout,
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream:
            FirebaseFirestore.instance.collection('organizations').snapshots(),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting &&
              !snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final orgs = <Map<String, dynamic>>[];
          if (snap.hasData) {
            for (final doc in snap.data!.docs) {
              final raw = doc.data() as ExpenseRecord;
              orgs.add(<String, dynamic>{...raw, 'orgId': doc.id});
            }
          }
          orgs.sort((a, b) => (a['name'] ?? '')
              .toString()
              .compareTo((b['name'] ?? '').toString()));

          return _tabIndex == 0
              ? _buildCollegesTab(orgs)
              : _buildSubscriptionsTab(orgs);
        },
      ),
      floatingActionButton: _tabIndex == 0
          ? FloatingActionButton.extended(
              backgroundColor: const Color(0xFF1B5E20),
              foregroundColor: Colors.white,
              onPressed: () => _showAddOrEditCollegeDialog(),
              icon: const Icon(Icons.add_business_rounded),
              label: const Text('Add College'),
            )
          : null,
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _tabIndex,
        selectedItemColor: const Color(0xFF1B5E20),
        onTap: (i) => setState(() => _tabIndex = i),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.account_balance_rounded),
            label: 'Colleges',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.workspace_premium_rounded),
            label: 'Subscriptions',
          ),
        ],
      ),
    );
  }
}
