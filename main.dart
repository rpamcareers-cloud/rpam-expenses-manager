import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart' as xl;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

typedef ExpenseRecord = Map<String, dynamic>;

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
  runApp(const RpamExpenseApp());
}

// ==================== AUTO-LOGOUT INACTIVITY WRAPPER ====================
class InactivityWrapper extends StatefulWidget {
  final Widget child;
  final Duration timeout;
  const InactivityWrapper({
    super.key,
    required this.child,
    this.timeout = const Duration(minutes: 10),
  });

  @override
  State<InactivityWrapper> createState() => _InactivityWrapperState();
}

class _InactivityWrapperState extends State<InactivityWrapper> {
  Timer? _idleTimer;

  @override
  void initState() {
    super.initState();
    _resetTimer();
  }

  void _resetTimer() {
    _idleTimer?.cancel();
    _idleTimer = Timer(widget.timeout, () async {
      if (FirebaseAuth.instance.currentUser != null) {
        await FirebaseAuth.instance.signOut();
      }
    });
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _resetTimer(),
      onPointerMove: (_) => _resetTimer(),
      child: widget.child,
    );
  }
}

class RpamExpenseApp extends StatelessWidget {
  const RpamExpenseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return InactivityWrapper(
      timeout: const Duration(minutes: 10),
      child: MaterialApp(
        title: 'RPAM Expenses Manager',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1B5E20)),
          useMaterial3: true,
          cardTheme: CardThemeData(
            elevation: 2,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        home: const AuthGate(),
      ),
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

// ==================== LOGIN AUDIT LOGGER (TIME, DEVICE, IP) ====================
Future<void> recordUserLoginAudit(User user, ExpenseRecord userData) async {
  String ipAddress = 'Unavailable';
  try {
    final res = await http
        .get(Uri.parse('https://api.ipify.org?format=json'))
        .timeout(const Duration(seconds: 4));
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
  await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
    'lastLoginAt': now,
    'lastDevice': deviceInfo,
    'lastIp': ipAddress,
  });

  await FirebaseFirestore.instance.collection('login_logs').add({
    'uid': user.uid,
    'name': userData['name'] ?? '',
    'email': userData['email'] ?? user.email ?? '',
    'role': userData['role'] ?? '',
    'department': userData['department'] ?? '',
    'device': deviceInfo,
    'ipAddress': ipAddress,
    'loginAt': now,
  });
}

// ==================== OFFICIAL COLLEGE LETTERHEAD FOR PDF/EXCEL/CSV ====================
Future<pw.Widget> buildPdfLetterhead(String reportTitle) async {
  final logoBytes = await rootBundle.load('assets/logo.png');
  final logoImage = pw.MemoryImage(logoBytes.buffer.asUint8List());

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
                pw.Text(
                  "Shri Baliraja Shikshan Sanstha, Someshwar's",
                  style: const pw.TextStyle(fontSize: 10),
                ),
                pw.Text(
                  'RAMRAO PATIL AYURVED',
                  style: pw.TextStyle(
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColor.fromHex('#8B0000'),
                  ),
                ),
                pw.Text(
                  'MAHAVIDYALAYA & RUGNALAYA',
                  style: pw.TextStyle(
                    fontSize: 13,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColor.fromHex('#8B0000'),
                  ),
                ),
                pw.Text(
                  'BUS STAND ROAD, PURNA-431511 TQ.PURNA DIST. PARBHANI',
                  style: const pw.TextStyle(fontSize: 8),
                ),
                pw.Text(
                  'Mob: 7620515721, 8007002174 / Ph: (02452) 254725 / Fax: (02452) 255088',
                  style: const pw.TextStyle(fontSize: 8),
                ),
                pw.Text(
                  'Email: rpampp@gmail.com / www.rpayurvedcollege.org',
                  style: const pw.TextStyle(fontSize: 8),
                ),
              ],
            ),
          ),
        ],
      ),
      pw.SizedBox(height: 4),
      pw.Divider(thickness: 1),
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('1) Recognized by NCISM, New Delhi',
              style: const pw.TextStyle(fontSize: 8)),
          pw.Text(
              '2) Affiliated to Maharashtra University of Health Sciences, Nashik',
              style: const pw.TextStyle(fontSize: 8)),
        ],
      ),
      pw.Divider(thickness: 1),
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('RefNo: rpampp',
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

void appendExcelLetterhead(xl.Sheet sheet, String reportTitle) {
  sheet.appendRow([
    xl.TextCellValue(
        "Shri Baliraja Shikshan Sanstha, Someshwar's - RAMRAO PATIL AYURVED MAHAVIDYALAYA & RUGNALAYA")
  ]);
  sheet.appendRow([
    xl.TextCellValue(
        'BUS STAND ROAD, PURNA-431511 TQ.PURNA DIST. PARBHANI | Mob: 7620515721, 8007002174 | Email: rpampp@gmail.com')
  ]);
  sheet.appendRow([
    xl.TextCellValue(
        '1) Recognized by NCISM, New Delhi | 2) Affiliated to Maharashtra University of Health Sciences, Nashik')
  ]);
  sheet.appendRow([
    xl.TextCellValue(
        'RefNo: rpampp | Date: ${DateFormat('dd/MM/yyyy').format(DateTime.now())} | $reportTitle')
  ]);
  sheet.appendRow([xl.TextCellValue('')]);
}

String csvLetterheadHeader(String reportTitle) {
  return '"Shri Baliraja Shikshan Sanstha, Someshwar\'s - RAMRAO PATIL AYURVED MAHAVIDYALAYA & RUGNALAYA"\n'
      '"BUS STAND ROAD, PURNA-431511 TQ.PURNA DIST. PARBHANI | Mob: 7620515721, 8007002174 | Email: rpampp@gmail.com"\n'
      '"1) Recognized by NCISM, New Delhi | 2) Affiliated to Maharashtra University of Health Sciences, Nashik"\n'
      '"RefNo: rpampp | Date: ${DateFormat('dd/MM/yyyy').format(DateTime.now())} | $reportTitle"\n\n';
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
        'Kya aap "$title" ki receipt permanently delete karna chahte hain?\n\nExpense entry safe rahegi, sirf receipt photo remove hogi.',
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
          content: Text('Receipt successfully delete kar di gayi!'),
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
          content: Text('Is expense ke liye koi receipt available nahi hai.')),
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
                      const Text('Receipt load nahi ho payi'),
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

// ==================== AUTH GATE WITH AUTO-UPDATE CHECK ====================
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkForAppUpdate());
  }

  Future<void> _checkForAppUpdate() async {
    try {
      int latestBuild = currentAppBuild;
      String downloadUrl = '';
      String downloadSizeLabel = '';
      final deviceAbi = getCurrentAndroidAbi();
      String releaseNotes =
          'RPAM Expenses Manager ka naya version aur improvements available hain.';

      final cfgDoc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('version')
          .get();
      if (cfgDoc.exists && cfgDoc.data() != null) {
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
        releaseNotes = (data['notes'] ?? releaseNotes).toString();
      } else {
        final res = await http
            .get(Uri.parse(githubLatestReleaseUrl))
            .timeout(const Duration(seconds: 5));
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

            for (final raw in assets) {
              final asset = raw as ExpenseRecord;
              final name = (asset['name'] ?? '').toString().toLowerCase();
              if (!name.endsWith('.apk')) continue;
              fallbackApkAsset ??= asset;
              if (deviceAbi.isNotEmpty && name.contains(deviceAbi)) {
                matchedAbiAsset = asset;
                break;
              }
            }

            final selectedAsset =
                matchedAbiAsset ?? fallbackApkAsset ?? (assets.first as ExpenseRecord);
            downloadUrl =
                (selectedAsset['browser_download_url'] ?? '').toString();
            final assetSize = ((selectedAsset['size'] ?? 0) as num).toInt();
            downloadSizeLabel = formatBytesToMb(assetSize);
          }
        }
      }

      if (latestBuild > currentAppBuild && downloadUrl.isNotEmpty && mounted) {
        final sizeLine = downloadSizeLabel.isNotEmpty
            ? '\nCompact Download: $downloadSizeLabel ($deviceAbi)'
            : '';
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.system_update, color: Color(0xFF1B5E20)),
                SizedBox(width: 8),
                Text('App Update Available'),
              ],
            ),
            content: Text(
              'New Version (Build #$latestBuild) ready hai.$sizeLine\n\n$releaseNotes',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Later'),
              ),
              ElevatedButton.icon(
                icon: const Icon(Icons.download),
                label: const Text('Update Now'),
                onPressed: () async {
                  final uri = Uri.parse(downloadUrl);
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                },
              ),
            ],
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
        if (!snapshot.hasData || snapshot.data == null) {
          return const LoginScreen();
        }
        return FutureBuilder<DocumentSnapshot>(
          future: FirebaseFirestore.instance
              .collection('users')
              .doc(snapshot.data!.uid)
              .get(),
          builder: (context, userDoc) {
            if (userDoc.connectionState == ConnectionState.waiting) {
              return const Scaffold(
                  body: Center(child: CircularProgressIndicator()));
            }
            if (!userDoc.hasData || !userDoc.data!.exists) {
              return const LoginScreen();
            }
            final data = userDoc.data!.data() as ExpenseRecord;
            final role = (data['role'] ?? 'employee').toString();
            if (role == 'admin') return AdminHomeScreen(adminData: data);
            if (role == 'accountant') {
              return AccountantHomeScreen(userData: data);
            }
            return EmployeeHomeScreen(userData: data);
          },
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

  Future<void> _login() async {
    setState(() => _loading = true);
    try {
      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _emailCtrl.text.trim(),
        password: _passCtrl.text.trim(),
      );
      if (cred.user != null) {
        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(cred.user!.uid)
            .get();
        if (doc.exists && doc.data() != null) {
          await recordUserLoginAudit(cred.user!, doc.data()!);
        }
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message ?? 'Login Failed'),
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
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Image.asset('assets/logo.png', height: 105),
              const SizedBox(height: 12),
              const Text(
                'RPAM Expenses Manager',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const Text(
                'Ramrao Patil Ayurved Mahavidyalaya & Rugnalaya',
                style: TextStyle(fontSize: 12, color: Colors.black54),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email ID',
                  prefixIcon: Icon(Icons.email_outlined),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _passCtrl,
                obscureText: _obscure,
                decoration: InputDecoration(
                  labelText: 'Password',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    icon: Icon(
                        _obscure ? Icons.visibility : Icons.visibility_off),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: _loading ? null : _login,
                  child: _loading
                      ? const CircularProgressIndicator()
                      : const Text('Login'),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Build v1.0.$currentAppBuild',
                style: TextStyle(fontSize: 11, color: Colors.black38),
              ),
            ],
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
    this.dashboardHeading = 'Mera Colorful Expense Dashboard',
  });

  @override
  State<PersonalExpenseSection> createState() => _PersonalExpenseSectionState();
}

class _PersonalExpenseSectionState extends State<PersonalExpenseSection> {
  final _titleCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _billNoCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  String _selectedCategory = expenseCategories.first;
  File? _receiptImage;
  bool _submitting = false;

  Future<void> _pickReceipt(ImageSource source) async {
    final picked = await ImagePicker().pickImage(source: source);
    if (picked != null) {
      setState(() => _receiptImage = File(picked.path));
    }
  }

  Future<void> _submitExpense() async {
    if (_titleCtrl.text.isEmpty ||
        _amountCtrl.text.isEmpty ||
        _receiptImage == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Title, Amount aur Receipt Photo zaroori hai')),
      );
      return;
    }
    setState(() => _submitting = true);
    try {
      final url = await compressAndUploadImage(_receiptImage!);
      if (url == null) throw Exception('Receipt upload failed');

      await FirebaseFirestore.instance.collection('expenses').add({
        'userId': widget.userData['uid'],
        'userName': widget.userData['name'],
        'department': widget.userData['department'],
        'category': _selectedCategory,
        'billNo': _billNoCtrl.text.trim(),
        'title': _titleCtrl.text.trim(),
        'description': _descCtrl.text.trim(),
        'amount': double.tryParse(_amountCtrl.text.trim()) ?? 0.0,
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
            content: Text('Expense submitted to Admin!'),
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
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _downloadUserPdf(List<QueryDocumentSnapshot> docs) async {
    final pdf = pw.Document();
    final userName = (widget.userData['name'] ?? '').toString();
    final dept = (widget.userData['department'] ?? '').toString();
    final header =
        await buildPdfLetterhead('Expense Statement - $userName ($dept)');

    pdf.addPage(
      pw.MultiPage(
        build: (context) => [
          header,
          pw.TableHelper.fromTextArray(
            headers: [
              'Date & Time',
              'Category',
              'Title',
              'Claimed',
              'Paid',
              'Status'
            ],
            data: docs.map((doc) {
              final d = doc.data() as ExpenseRecord;
              final ts = d['createdAt'] as Timestamp?;
              return [
                formatDateTime(ts),
                (d['category'] ?? '').toString(),
                (d['title'] ?? '').toString(),
                'Rs.${d['amount']}',
                'Rs.${d['paidAmount']}',
                (d['status'] ?? '').toString(),
              ];
            }).toList(),
          ),
        ],
      ),
    );
    final dir = await getTemporaryDirectory();
    final file = File(
        '${dir.path}/My_RPAM_Expenses_${userName.replaceAll(' ', '_')}.pdf');
    await file.writeAsBytes(await pdf.save());
    await Share.shareXFiles([XFile(file.path)],
        text: 'My RPAM Expense Statement');
  }

  Future<void> _downloadUserExcel(List<QueryDocumentSnapshot> docs) async {
    final userName = (widget.userData['name'] ?? '').toString();
    final dept = (widget.userData['department'] ?? '').toString();
    var excel = xl.Excel.createExcel();
    xl.Sheet sheet = excel['MyExpenses'];
    appendExcelLetterhead(sheet, 'Expense Statement - $userName ($dept)');

    sheet.appendRow([
      xl.TextCellValue('Date & Time'),
      xl.TextCellValue('Category'),
      xl.TextCellValue('Bill No'),
      xl.TextCellValue('Title'),
      xl.TextCellValue('Description'),
      xl.TextCellValue('Claimed Amount'),
      xl.TextCellValue('Paid Amount'),
      xl.TextCellValue('Status'),
    ]);

    for (var doc in docs) {
      final d = doc.data() as ExpenseRecord;
      final ts = d['createdAt'] as Timestamp?;
      sheet.appendRow([
        xl.TextCellValue(formatDateTime(ts)),
        xl.TextCellValue((d['category'] ?? '').toString()),
        xl.TextCellValue((d['billNo'] ?? '').toString()),
        xl.TextCellValue((d['title'] ?? '').toString()),
        xl.TextCellValue((d['description'] ?? '').toString()),
        xl.DoubleCellValue(((d['amount'] ?? 0) as num).toDouble()),
        xl.DoubleCellValue(((d['paidAmount'] ?? 0) as num).toDouble()),
        xl.TextCellValue((d['status'] ?? '').toString()),
      ]);
    }

    final bytes = excel.encode();
    if (bytes == null) return;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/My_RPAM_Expenses.xlsx');
    await file.writeAsBytes(bytes);
    await Share.shareXFiles([XFile(file.path)], text: 'My RPAM Expenses Excel');
  }

  @override
  Widget build(BuildContext context) {
    final deptName = (widget.userData['department'] ?? '').toString();
    final userName = (widget.userData['name'] ?? '').toString();
    final photoUrl = (widget.userData['photoUrl'] ?? '').toString();
    final deptColor = getDepartmentColor(deptName);

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('expenses')
          .where('userId', isEqualTo: widget.userData['uid'])
          .snapshots(),
      builder: (context, snap) {
        final docs = snap.data?.docs ?? <QueryDocumentSnapshot>[];
        double totalClaimed = 0;
        double totalPaid = 0;
        double totalPending = 0;
        int pendingCount = 0;

        for (var doc in docs) {
          final d = doc.data() as ExpenseRecord;
          final amt = ((d['amount'] ?? 0) as num).toDouble();
          final paid = ((d['paidAmount'] ?? 0) as num).toDouble();
          totalClaimed += amt;
          totalPaid += paid;
          if (d['status'] == 'pending_admin' ||
              d['status'] == 'approved_admin') {
            pendingCount++;
            totalPending += amt;
          }
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Card(
                color: deptColor.withValues(alpha: 0.1),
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
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Row(
                    children: [
                      Icon(getDepartmentIcon(deptName),
                          size: 14, color: deptColor),
                      const SizedBox(width: 4),
                      Expanded(child: Text('Department: $deptName')),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                widget.dashboardHeading,
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: GradientStatCard(
                      title: 'Total Kharcha',
                      value: 'Rs.${totalClaimed.toStringAsFixed(0)}',
                      icon: Icons.account_balance_wallet,
                      colors: const [Color(0xFF1565C0), Color(0xFF42A5F5)],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: GradientStatCard(
                      title: 'Total Paid',
                      value: 'Rs.${totalPaid.toStringAsFixed(0)}',
                      icon: Icons.check_circle,
                      colors: const [Color(0xFF2E7D32), Color(0xFF66BB6A)],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: GradientStatCard(
                      title: 'Pending ($pendingCount)',
                      value: 'Rs.${totalPending.toStringAsFixed(0)}',
                      icon: Icons.hourglass_bottom,
                      colors: const [Color(0xFFEF6C00), Color(0xFFFFA726)],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              GraphicalBreakdownCard(
                heading: 'My Expense Graphical Status',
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
              const Divider(height: 28),
              const Text(
                'Naya Expense Upload Karein',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: _selectedCategory,
                decoration: const InputDecoration(
                  labelText: 'Expense Category',
                  border: OutlineInputBorder(),
                ),
                items: expenseCategories
                    .map((c) =>
                        DropdownMenuItem<String>(value: c, child: Text(c)))
                    .toList(),
                onChanged: (v) => setState(
                    () => _selectedCategory = v ?? expenseCategories.first),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Expense Title (e.g., Lab Chemicals)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _amountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Amount (Rs)',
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
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _descCtrl,
                decoration: const InputDecoration(
                  labelText: 'Details / Note',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ElevatedButton.icon(
                    onPressed: () => _pickReceipt(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt),
                    label: const Text('Camera'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _pickReceipt(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library),
                    label: const Text('Gallery'),
                  ),
                  if (_receiptImage != null)
                    const Text(
                      'Receipt Selected ✓',
                      style: TextStyle(
                          color: Colors.green, fontWeight: FontWeight.bold),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton(
                  onPressed: _submitting ? null : _submitExpense,
                  child: _submitting
                      ? const CircularProgressIndicator()
                      : const Text('Submit Expense'),
                ),
              ),
              const Divider(height: 32),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Meri Expenses History (${docs.length})',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (docs.isNotEmpty) ...[
                    IconButton(
                      icon:
                          const Icon(Icons.picture_as_pdf, color: Colors.red),
                      tooltip: 'Download History PDF',
                      onPressed: () => _downloadUserPdf(docs),
                    ),
                    IconButton(
                      icon:
                          const Icon(Icons.table_chart, color: Colors.green),
                      tooltip: 'Download History Excel',
                      onPressed: () => _downloadUserExcel(docs),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              if (!snap.hasData)
                const Center(child: CircularProgressIndicator())
              else if (docs.isEmpty)
                const Text('Abhi tak koi expense request nahi bheji gayi hai.')
              else
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final d = docs[i].data() as ExpenseRecord;
                    final ts = d['createdAt'] as Timestamp?;
                    final reason = (d['rejectionReason'] ?? '').toString();
                    final receiptUrl = (d['receiptUrl'] ?? '').toString().trim();
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    '${d['title']} - Rs.${d['amount']}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15),
                                  ),
                                ),
                                if (receiptUrl.isNotEmpty)
                                  IconButton(
                                    icon: const Icon(Icons.receipt_long,
                                        color: Colors.green),
                                    onPressed: () => showReceiptDialog(
                                      context,
                                      receiptUrl,
                                      (d['title'] ?? '').toString(),
                                    ),
                                  )
                                else
                                  const Tooltip(
                                    message: 'Receipt deleted by Admin',
                                    child: Padding(
                                      padding: EdgeInsets.all(8),
                                      child: Icon(Icons.no_photography_outlined,
                                          color: Colors.grey, size: 20),
                                    ),
                                  ),
                              ],
                            ),
                            Text(
                              '${d['category'] ?? ''} | ${formatDateTime(ts)}',
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.black54),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                buildStatusBadge(d['status'].toString()),
                                const SizedBox(width: 8),
                                Text('Paid: Rs.${d['paidAmount']}',
                                    style: const TextStyle(fontSize: 12)),
                              ],
                            ),
                            if (reason.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Reject Reason: $reason',
                                style: const TextStyle(
                                    color: Colors.red,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

// ==================== EMPLOYEE SCREEN ====================
class EmployeeHomeScreen extends StatelessWidget {
  final ExpenseRecord userData;
  const EmployeeHomeScreen({super.key, required this.userData});

  @override
  Widget build(BuildContext context) {
    final photoUrl = (userData['photoUrl'] ?? '').toString();
    final userName = (userData['name'] ?? '').toString();
    final dept = (userData['department'] ?? '').toString();

    return Scaffold(
      appBar: AppBar(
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
              child: Text(
                '$userName ($dept)',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => FirebaseAuth.instance.signOut(),
          ),
        ],
      ),
      body: PersonalExpenseSection(userData: userData),
    );
  }
}

// ==================== ADMIN SCREEN (5 TABS) ====================
class AdminHomeScreen extends StatefulWidget {
  final ExpenseRecord adminData;
  const AdminHomeScreen({super.key, required this.adminData});

  @override
  State<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends State<AdminHomeScreen> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      const AdminApprovalsAndDashboardTab(),
      const AdminDepartmentWiseViewTab(isAdmin: true),
      const AdminDepartmentsTab(),
      const AdminUsersTab(),
      const AdminReportsTab(isAdmin: true),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('RPAM Expenses Manager (Admin)'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => FirebaseAuth.instance.signOut(),
          ),
        ],
      ),
      body: pages[_tabIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard), label: 'Dashboard'),
          NavigationDestination(
              icon: Icon(Icons.folder_shared), label: 'Dept View'),
          NavigationDestination(icon: Icon(Icons.apartment), label: 'Depts'),
          NavigationDestination(icon: Icon(Icons.people), label: 'Users'),
          NavigationDestination(icon: Icon(Icons.analytics), label: 'Reports'),
        ],
      ),
    );
  }
}

// ---------- TAB 1: ADMIN GRAPHICAL DASHBOARD & APPROVALS (WITH RE-APPROVE) ----------
class AdminApprovalsAndDashboardTab extends StatefulWidget {
  const AdminApprovalsAndDashboardTab({super.key});

  @override
  State<AdminApprovalsAndDashboardTab> createState() =>
      _AdminApprovalsAndDashboardTabState();
}

class _AdminApprovalsAndDashboardTabState
    extends State<AdminApprovalsAndDashboardTab> {
  String _statusFilter = 'All';
  String _searchQuery = '';

  void _showAdminCorrectionDialog(BuildContext context, DocumentSnapshot doc) {
    final d = doc.data() as ExpenseRecord;
    final titleCtrl =
        TextEditingController(text: (d['title'] ?? '').toString());
    final amtCtrl = TextEditingController(text: (d['amount'] ?? 0).toString());
    final noteCtrl =
        TextEditingController(text: (d['description'] ?? '').toString());

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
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
                decoration: const InputDecoration(labelText: 'Title'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: amtCtrl,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'Corrected Amount (Rs)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(labelText: 'Admin Note'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              await doc.reference.update({
                'title': titleCtrl.text.trim(),
                'amount': double.tryParse(amtCtrl.text.trim()) ??
                    ((d['amount'] ?? 0) as num).toDouble(),
                'description': noteCtrl.text.trim(),
                'status': 'approved_admin',
                'rejectionReason': '',
              });
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Re-Approve & Send to Accounts'),
          ),
        ],
      ),
    );
  }

  void _showAdminRejectDialog(BuildContext context, DocumentSnapshot doc) {
    final reasonCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Reject Request'),
        content: TextField(
          controller: reasonCtrl,
          decoration: const InputDecoration(
            labelText: 'Reason of Rejection (Optional)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              await doc.reference.update({
                'status': 'rejected',
                'rejectionReason': reasonCtrl.text.trim(),
              });
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Confirm Reject',
                style: TextStyle(color: Colors.white)),
          ),
        ],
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
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snap.data!.docs;

        double todayTotal = 0;
        double monthTotal = 0;
        double totalPaid = 0;
        double pendingTotal = 0;
        int rejectedByAccCount = 0;
        final Map<String, double> deptTotals = {};
        final Map<String, double> catTotals = {};
        final now = DateTime.now();

        for (var doc in docs) {
          final data = doc.data() as ExpenseRecord;
          final amt = ((data['amount'] ?? 0) as num).toDouble();
          final paid = ((data['paidAmount'] ?? 0) as num).toDouble();
          final dept = (data['department'] ?? 'Other').toString();
          final cat = (data['category'] ?? 'General').toString();

          deptTotals[dept] = (deptTotals[dept] ?? 0) + amt;
          catTotals[cat] = (catTotals[cat] ?? 0) + amt;
          totalPaid += paid;
          if (data['status'] == 'pending_admin') {
            pendingTotal += amt;
          }
          if (data['status'] == 'rejected_accountant') {
            rejectedByAccCount++;
          }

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

        final visibleDocs = docs.where((doc) {
          final d = doc.data() as ExpenseRecord;
          if (_statusFilter != 'All' && d['status'] != _statusFilter) {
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

        return SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: GradientStatCard(
                      title: 'Aaj Ka Kharcha',
                      value: 'Rs.${todayTotal.toStringAsFixed(0)}',
                      icon: Icons.today,
                      colors: const [Color(0xFF1B5E20), Color(0xFF43A047)],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: GradientStatCard(
                      title: 'Is Mahine Ka',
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
                      title: 'Pending Approval',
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
              if (rejectedByAccCount > 0) ...[
                const SizedBox(height: 8),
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
                        'Neeche "Correct & Re-Approve" par click karke wapas bhejein.'),
                    onTap: () =>
                        setState(() => _statusFilter = 'rejected_accountant'),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              GraphicalBreakdownCard(
                heading: 'Department-Wise Expense Graph',
                values: deptTotals,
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
              GraphicalBreakdownCard(
                heading: 'Category-Wise Spend Analytics',
                values: catTotals,
                palette: const [
                  Color(0xFF00897B),
                  Color(0xFF3949AB),
                  Color(0xFFD81B60),
                  Color(0xFFF4511E),
                  Color(0xFF43A047),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      decoration: const InputDecoration(
                        hintText: 'Search employee, dept, title...',
                        prefixIcon: Icon(Icons.search),
                        isDense: true,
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
                      ],
                      onChanged: (v) =>
                          setState(() => _statusFilter = v ?? 'All'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: visibleDocs.length,
                itemBuilder: (context, i) {
                  final doc = visibleDocs[i];
                  final d = doc.data() as ExpenseRecord;
                  final ts = d['createdAt'] as Timestamp?;
                  final dept = (d['department'] ?? '').toString();
                  final reason = (d['rejectionReason'] ?? '').toString();
                  final receiptUrl = (d['receiptUrl'] ?? '').toString().trim();
                  final receiptTitle = '${d['department']}_${d['title']}';

                  return Card(
                    margin: const EdgeInsets.symmetric(vertical: 6),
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
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16),
                                ),
                              ),
                              buildStatusBadge(d['status'].toString()),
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
                                'Accountant Rejection Note: $reason',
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
                                  icon: const Icon(Icons.delete_outline,
                                      size: 18),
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
                              if (d['status'] == 'pending_admin') ...[
                                ElevatedButton(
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
                              if (d['status'] == 'rejected_accountant')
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
      },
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
                        .map((d) => d['name'].toString())
                        .toList() ??
                    <String>[]),
              ];
              return DropdownButtonFormField<String>(
                value: depts.contains(_selectedDept) ? _selectedDept : 'All',
                decoration: const InputDecoration(
                  labelText: 'Department Chunein (Sabhi Requests Dekhne Ke Liye)',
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
                                'Is department mein abhi koi request nahi hai.'),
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
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _deptCtrl,
                  decoration: const InputDecoration(
                    labelText: 'BAMS Department Naam (e.g., Panchakarma, OPD)',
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
                final docs = snap.data!.docs;
                if (docs.isEmpty) {
                  return const Center(
                      child:
                          Text('Abhi koi department add nahi kiya gaya hai.'));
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
        const SnackBar(content: Text('Profile photo upload ho rahi hai...')),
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
            content: Text('Sabhi details aur min 6-digit password bharein')),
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
          const Text(
            'Naya Employee / Accountant Banayein',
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
                  final logs = logSnap.data?.docs ?? <QueryDocumentSnapshot>[];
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
              return ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: snap.data!.docs.length,
                itemBuilder: (context, i) {
                  final userDoc = snap.data!.docs[i];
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
                                    'Password reset link ${u['email']} par bhej diya gaya hai'),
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

// ---------- TAB 5: REUSABLE REPORTS TAB (USED BY BOTH ADMIN & ACCOUNTANT) ----------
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
  String _filterType = 'Daily';
  String _selectedDept = 'All';

  List<QueryDocumentSnapshot> _filterDocSnapshots(
      List<QueryDocumentSnapshot> docs) {
    final now = DateTime.now();
    final sevenDaysAgo = now.subtract(const Duration(days: 7));

    return docs.where((doc) {
      final d = doc.data() as ExpenseRecord;
      if (_selectedDept != 'All' && d['department'] != _selectedDept) {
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
      }
      return true;
    }).toList();
  }

  Future<void> _exportExcel(List<ExpenseRecord> data) async {
    final title =
        '${widget.reportPrefix} - $_filterType Expense Report ($_selectedDept)';
    var excel = xl.Excel.createExcel();
    xl.Sheet sheet = excel['Expenses'];
    appendExcelLetterhead(sheet, title);

    sheet.appendRow([
      xl.TextCellValue('Date & Time'),
      xl.TextCellValue('Department'),
      xl.TextCellValue('Category'),
      xl.TextCellValue('Employee'),
      xl.TextCellValue('Title'),
      xl.TextCellValue('Claimed Amount'),
      xl.TextCellValue('Paid Amount'),
      xl.TextCellValue('Payment Mode'),
      xl.TextCellValue('Status'),
    ]);

    for (var d in data) {
      final ts = d['createdAt'] as Timestamp?;
      sheet.appendRow([
        xl.TextCellValue(formatDateTime(ts)),
        xl.TextCellValue((d['department'] ?? '').toString()),
        xl.TextCellValue((d['category'] ?? '').toString()),
        xl.TextCellValue((d['userName'] ?? '').toString()),
        xl.TextCellValue((d['title'] ?? '').toString()),
        xl.DoubleCellValue(((d['amount'] ?? 0) as num).toDouble()),
        xl.DoubleCellValue(((d['paidAmount'] ?? 0) as num).toDouble()),
        xl.TextCellValue((d['paymentMode'] ?? '').toString()),
        xl.TextCellValue((d['status'] ?? '').toString()),
      ]);
    }

    final bytes = excel.encode();
    if (bytes == null) return;
    final dir = await getTemporaryDirectory();
    final file =
        File('${dir.path}/RPAM_${_filterType}_${_selectedDept}_Report.xlsx');
    await file.writeAsBytes(bytes);
    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'RPAM Expenses Manager - Excel Report',
    );
  }

  Future<void> _exportPdf(List<ExpenseRecord> data) async {
    final title =
        '${widget.reportPrefix} - $_filterType Expense Report ($_selectedDept)';
    final header = await buildPdfLetterhead(title);
    final pdf = pw.Document();
    pdf.addPage(
      pw.MultiPage(
        build: (context) => [
          header,
          pw.TableHelper.fromTextArray(
            headers: [
              'Date & Time',
              'Dept',
              'Employee',
              'Title',
              'Amount',
              'Paid',
              'Status',
            ],
            data: data.map((d) {
              final ts = d['createdAt'] as Timestamp?;
              return [
                formatDateTime(ts),
                (d['department'] ?? '').toString(),
                (d['userName'] ?? '').toString(),
                (d['title'] ?? '').toString(),
                'Rs.${d['amount']}',
                'Rs.${d['paidAmount']}',
                (d['status'] ?? '').toString(),
              ];
            }).toList(),
          ),
        ],
      ),
    );
    final dir = await getTemporaryDirectory();
    final file =
        File('${dir.path}/RPAM_${_filterType}_${_selectedDept}_Report.pdf');
    await file.writeAsBytes(await pdf.save());
    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'RPAM Expenses Manager - PDF Report',
    );
  }

  Future<void> _exportCsv(List<ExpenseRecord> data) async {
    final title =
        '${widget.reportPrefix} - $_filterType Expense Report ($_selectedDept)';
    final buffer = StringBuffer(csvLetterheadHeader(title));
    buffer.writeln(
        'Date & Time,Department,Category,Employee,Title,Claimed,Paid,Mode,Status');
    for (var d in data) {
      final ts = d['createdAt'] as Timestamp?;
      buffer.writeln(
          '"${formatDateTime(ts)}","${d['department']}","${d['category'] ?? ''}","${d['userName']}","${d['title']}",${d['amount']},${d['paidAmount']},"${d['paymentMode'] ?? ''}",${d['status']}');
    }
    final dir = await getTemporaryDirectory();
    final file =
        File('${dir.path}/RPAM_${_filterType}_${_selectedDept}_Report.csv');
    await file.writeAsString(buffer.toString());
    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'RPAM Expenses Manager - CSV Report',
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
        final List<QueryDocumentSnapshot> filteredDocs = expSnap.hasData
            ? _filterDocSnapshots(expSnap.data!.docs)
            : <QueryDocumentSnapshot>[];
        final List<ExpenseRecord> filteredData =
            filteredDocs.map((e) => e.data() as ExpenseRecord).toList();
        double totalClaimed = 0;
        double totalPaid = 0;
        for (var d in filteredData) {
          totalClaimed += ((d['amount'] ?? 0) as num).toDouble();
          totalPaid += ((d['paidAmount'] ?? 0) as num).toDouble();
        }

        return Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _filterType,
                      decoration: const InputDecoration(
                        labelText: 'Report Type',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                            value: 'Daily', child: Text('Daily (Today)')),
                        DropdownMenuItem(
                            value: 'Weekly', child: Text('Weekly (7 Days)')),
                        DropdownMenuItem(
                            value: 'Monthly', child: Text('Monthly')),
                        DropdownMenuItem(value: 'All', child: Text('All Time')),
                      ],
                      onChanged: (v) =>
                          setState(() => _filterType = v ?? 'Daily'),
                    ),
                  ),
                  const SizedBox(width: 10),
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
                                  .map((d) => d['name'].toString())
                                  .toList() ??
                              <String>[]),
                        ];
                        return DropdownButtonFormField<String>(
                          value: depts.contains(_selectedDept)
                              ? _selectedDept
                              : 'All',
                          decoration: const InputDecoration(
                            labelText: 'Department',
                            border: OutlineInputBorder(),
                          ),
                          items: depts
                              .map((d) => DropdownMenuItem<String>(
                                  value: d, child: Text(d)))
                              .toList(),
                          onChanged: (v) =>
                              setState(() => _selectedDept = v ?? 'All'),
                        );
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Card(
                color: Colors.green.shade50,
                child: ListTile(
                  title: Text(
                    'Preview: $_filterType ($_selectedDept) — ${filteredData.length} Entries',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  subtitle: Text(
                    'Claimed: Rs.${totalClaimed.toStringAsFixed(0)} | Paid: Rs.${totalPaid.toStringAsFixed(0)}',
                  ),
                ),
              ),
              Expanded(
                child: !expSnap.hasData
                    ? const Center(child: CircularProgressIndicator())
                    : filteredData.isEmpty
                        ? const Center(
                            child: Text('Is filter mein koi record nahi hai.'),
                          )
                        : ListView.builder(
                            itemCount: filteredDocs.length,
                            itemBuilder: (context, i) {
                              final doc = filteredDocs[i];
                              final d = filteredData[i];
                              final ts = d['createdAt'] as Timestamp?;
                              final receiptUrl =
                                  (d['receiptUrl'] ?? '').toString().trim();
                              return ListTile(
                                dense: true,
                                title: Text(
                                    '${d['title']} (${d['department']}) - Rs.${d['amount']}'),
                                subtitle: Text(
                                    '${d['userName']} | ${formatDateTime(ts)} | ${d['status']}'),
                                trailing: receiptUrl.isNotEmpty
                                    ? Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            icon: const Icon(Icons.receipt,
                                                size: 20),
                                            tooltip: 'View Receipt',
                                            onPressed: () => showReceiptDialog(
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
                              );
                            },
                          ),
              ),
              const Divider(),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: filteredData.isEmpty
                          ? null
                          : () => _exportPdf(filteredData),
                      icon: const Icon(Icons.picture_as_pdf, size: 18),
                      label: const Text('PDF'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: filteredData.isEmpty
                          ? null
                          : () => _exportExcel(filteredData),
                      icon: const Icon(Icons.table_chart, size: 18),
                      label: const Text('Excel'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: filteredData.isEmpty
                          ? null
                          : () => _exportCsv(filteredData),
                      icon: const Icon(Icons.text_snippet, size: 18),
                      label: const Text('CSV'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

// ==================== ACCOUNTANT SCREEN (4 TABS WITH PROFILE PHOTO) ====================
class AccountantHomeScreen extends StatefulWidget {
  final ExpenseRecord userData;
  const AccountantHomeScreen({super.key, required this.userData});

  @override
  State<AccountantHomeScreen> createState() => _AccountantHomeScreenState();
}

class _AccountantHomeScreenState extends State<AccountantHomeScreen> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final photoUrl = (widget.userData['photoUrl'] ?? '').toString();
    final userName = (widget.userData['name'] ?? 'Accounts').toString();
    final dept = (widget.userData['department'] ?? 'Accounts').toString();

    final pages = [
      const AccountantDashboardAndBillsTab(),
      const AdminDepartmentWiseViewTab(),
      PersonalExpenseSection(
        userData: widget.userData,
        dashboardHeading: 'Accountant Personal Expense Entry',
      ),
      const AdminReportsTab(reportPrefix: 'Accounts'),
    ];

    return Scaffold(
      appBar: AppBar(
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
              child: Text(
                'RPAM Accounts - $userName',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => FirebaseAuth.instance.signOut(),
          ),
        ],
      ),
      body: pages[_tabIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard), label: 'Dashboard'),
          NavigationDestination(
              icon: Icon(Icons.folder_shared), label: 'Dept View'),
          NavigationDestination(
              icon: Icon(Icons.add_card), label: 'My Expense'),
          NavigationDestination(icon: Icon(Icons.analytics), label: 'Reports'),
        ],
      ),
    );
  }
}

class AccountantDashboardAndBillsTab extends StatefulWidget {
  const AccountantDashboardAndBillsTab({super.key});

  @override
  State<AccountantDashboardAndBillsTab> createState() =>
      _AccountantDashboardAndBillsTabState();
}

class _AccountantDashboardAndBillsTabState
    extends State<AccountantDashboardAndBillsTab> {
  String _filterStatus = 'All';

  void _showPaymentDialog(BuildContext context, DocumentSnapshot doc) {
    final d = doc.data() as ExpenseRecord;
    final paidCtrl = TextEditingController(text: d['amount'].toString());
    final txnCtrl = TextEditingController();
    String mode = 'UPI / Bank Transfer';

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Pay ${d['userName']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: paidCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Paid Amount (Rs)'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: mode,
              items: const [
                DropdownMenuItem(
                    value: 'UPI / Bank Transfer',
                    child: Text('UPI / Bank Transfer')),
                DropdownMenuItem(value: 'Cash', child: Text('Cash')),
                DropdownMenuItem(value: 'Cheque', child: Text('Cheque')),
              ],
              onChanged: (v) => mode = v ?? 'UPI / Bank Transfer',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: txnCtrl,
              decoration: const InputDecoration(
                  labelText: 'UTR / Cheque / Voucher Note'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              await doc.reference.update({
                'status': 'paid',
                'paidAmount': double.tryParse(paidCtrl.text) ?? 0.0,
                'paymentMode': txnCtrl.text.trim().isEmpty
                    ? mode
                    : '$mode (${txnCtrl.text.trim()})',
                'paidAt': FieldValue.serverTimestamp(),
              });
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Confirm Payment'),
          ),
        ],
      ),
    );
  }

  void _showAccountantRejectDialog(BuildContext context, DocumentSnapshot doc) {
    final reasonCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Reject Approved Bill'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Ye bill Admin ke paas wapas correction ke liye jayega:',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: reasonCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Reason of Reject (Zaroori)',
                hintText: 'e.g., Bill unclear, GST missing, Amount mismatch',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              if (reasonCtrl.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                      content:
                          Text('Reject karne ka reason likhna zaroori hai')),
                );
                return;
              }
              await doc.reference.update({
                'status': 'rejected_accountant',
                'rejectionReason': reasonCtrl.text.trim(),
              });
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Reject & Send Back to Admin',
                style: TextStyle(color: Colors.white)),
          ),
        ],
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
        final docs = snap.data!.docs;

        double pendingPayAmount = 0;
        double paidTotalAmount = 0;
        int pendingCount = 0;
        int paidCount = 0;
        final Map<String, double> deptPaidMap = {};
        final Map<String, double> deptPendingMap = {};

        for (var doc in docs) {
          final d = doc.data() as ExpenseRecord;
          final amt = ((d['amount'] ?? 0) as num).toDouble();
          final paid = ((d['paidAmount'] ?? 0) as num).toDouble();
          final dept = (d['department'] ?? 'Other').toString();

          if (d['status'] == 'approved_admin') {
            pendingPayAmount += amt;
            pendingCount++;
            deptPendingMap[dept] = (deptPendingMap[dept] ?? 0) + amt;
          } else if (d['status'] == 'paid') {
            paidTotalAmount += paid;
            paidCount++;
            deptPaidMap[dept] = (deptPaidMap[dept] ?? 0) + paid;
          }
        }

        final visibleDocs = docs.where((doc) {
          final d = doc.data() as ExpenseRecord;
          if (_filterStatus == 'All') return true;
          return d['status'] == _filterStatus;
        }).toList();

        return SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: GradientStatCard(
                      title: 'Pending Payment ($pendingCount)',
                      value: 'Rs.${pendingPayAmount.toStringAsFixed(0)}',
                      icon: Icons.pending_actions,
                      colors: const [Color(0xFFE65100), Color(0xFFFB8C00)],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: GradientStatCard(
                      title: 'Total Paid ($paidCount)',
                      value: 'Rs.${paidTotalAmount.toStringAsFixed(0)}',
                      icon: Icons.check_circle,
                      colors: const [Color(0xFF1B5E20), Color(0xFF43A047)],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              GraphicalBreakdownCard(
                heading: 'Department-Wise Paid Amount',
                values: deptPaidMap,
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
                values: deptPendingMap,
                palette: const [
                  Color(0xFFE65100),
                  Color(0xFFD81B60),
                  Color(0xFF3949AB),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Approved & Paid Bills',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  DropdownButton<String>(
                    value: _filterStatus,
                    items: const [
                      DropdownMenuItem(value: 'All', child: Text('All')),
                      DropdownMenuItem(
                          value: 'approved_admin', child: Text('Pending Pay')),
                      DropdownMenuItem(value: 'paid', child: Text('Paid')),
                      DropdownMenuItem(
                          value: 'rejected_accountant',
                          child: Text('Rejected')),
                    ],
                    onChanged: (v) =>
                        setState(() => _filterStatus = v ?? 'All'),
                  ),
                ],
              ),
              if (visibleDocs.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child:
                      Center(child: Text('Is filter mein koi bill nahi hai.')),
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
                    final status = d['status'].toString();
                    final dept = (d['department'] ?? '').toString();
                    final receiptUrl =
                        (d['receiptUrl'] ?? '').toString().trim();

                    return Card(
                      margin: const EdgeInsets.symmetric(vertical: 6),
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
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15),
                                  ),
                                ),
                                buildStatusBadge(status),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                                '${d['userName']} ($dept) | ${d['category'] ?? ''}'),
                            Text(
                              '${formatDateTime(ts)} | Paid: Rs.${d['paidAmount']} (${d['paymentMode']})',
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.black54),
                            ),
                            if ((d['rejectionReason'] ?? '')
                                .toString()
                                .isNotEmpty)
                              Text(
                                'Reject Reason: ${d['rejectionReason']}',
                                style: const TextStyle(
                                    color: Colors.red, fontSize: 12),
                              ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                if (receiptUrl.isNotEmpty)
                                  TextButton.icon(
                                    icon: const Icon(Icons.receipt),
                                    label: const Text('Receipt'),
                                    onPressed: () => showReceiptDialog(
                                      context,
                                      receiptUrl,
                                      '${d['department']}_${d['title']}',
                                    ),
                                  )
                                else
                                  const Padding(
                                    padding: EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 6),
                                    child: Text(
                                      'No Receipt',
                                      style: TextStyle(
                                          fontSize: 12, color: Colors.grey),
                                    ),
                                  ),
                                if (status == 'approved_admin') ...[
                                  ElevatedButton.icon(
                                    onPressed: () =>
                                        _showPaymentDialog(context, doc),
                                    icon: const Icon(Icons.payments, size: 16),
                                    label: const Text('Pay'),
                                  ),
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.red),
                                    onPressed: () =>
                                        _showAccountantRejectDialog(
                                            context, doc),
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
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}
