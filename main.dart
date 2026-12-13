import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart' as xl;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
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

typedef ExpenseRecord = Map<String, dynamic>;

const String cloudinaryCloudName = "gkzl6iaj";
const String cloudinaryUploadPreset = "lj2fcpqk";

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

// ==================== OFFICIAL COLLEGE LETTERHEAD FOR PDF ====================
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

// ==================== RECEIPT VIEW & DOWNLOAD DIALOG ====================
void showReceiptDialog(BuildContext context, String imageUrl, String title) {
  bool downloading = false;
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
                  imageUrl,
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
            if (downloading) const LinearProgressIndicator(),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.download),
            label: const Text('Download / Share'),
            onPressed: downloading
                ? null
                : () async {
                    setDialogState(() => downloading = true);
                    try {
                      final response = await http.get(Uri.parse(imageUrl));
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
                      setDialogState(() => downloading = false);
                    }
                  },
          ),
        ],
      ),
    ),
  );
}

// ==================== GRAPHICAL BAR CHART WIDGET ====================
class GraphicalBreakdownCard extends StatelessWidget {
  final String heading;
  final Map<String, double> values;
  final List<Color> palette;

  const GraphicalBreakdownCard({
    super.key,
    required this.heading,
    required this.values,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) return const SizedBox.shrink();
    final double maxVal =
        values.values.fold<double>(0, (m, v) => v > m ? v : m);
    final entries = values.entries.toList();

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.bar_chart_rounded, color: Color(0xFF1B5E20)),
                const SizedBox(width: 6),
                Text(
                  heading,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...List.generate(entries.length, (i) {
              final e = entries[i];
              final ratio =
                  maxVal > 0 ? (e.value / maxVal).clamp(0.0, 1.0) : 0.0;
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
                          'Rs.${e.value.toStringAsFixed(0)}',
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

// ==================== COLORFUL GRADIENT STAT CARD ====================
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

// ==================== AUTH GATE ====================
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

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

  Future<void> _login() async {
    setState(() => _loading = true);
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _emailCtrl.text.trim(),
        password: _passCtrl.text.trim(),
      );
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
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _passCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password',
                  border: OutlineInputBorder(),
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
            ],
          ),
        ),
      ),
    );
  }
}

// ==================== IMAGE COMPRESS + CLOUDINARY HELPER ====================
Future<String?> compressAndUploadReceipt(File rawFile) async {
  final dir = await getTemporaryDirectory();
  final targetPath =
      '${dir.path}/rpam_receipt_${DateTime.now().millisecondsSinceEpoch}.jpg';

  final compressed = await FlutterImageCompress.compressAndGetFile(
    rawFile.absolute.path,
    targetPath,
    quality: 65,
    minWidth: 1024,
    minHeight: 1024,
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

// ==================== EMPLOYEE DASHBOARD & EXPENSE SCREEN ====================
class EmployeeHomeScreen extends StatefulWidget {
  final ExpenseRecord userData;
  const EmployeeHomeScreen({super.key, required this.userData});

  @override
  State<EmployeeHomeScreen> createState() => _EmployeeHomeScreenState();
}

class _EmployeeHomeScreenState extends State<EmployeeHomeScreen> {
  final _titleCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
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
      final url = await compressAndUploadReceipt(_receiptImage!);
      if (url == null) throw Exception('Receipt upload failed');

      await FirebaseFirestore.instance.collection('expenses').add({
        'userId': widget.userData['uid'],
        'userName': widget.userData['name'],
        'department': widget.userData['department'],
        'title': _titleCtrl.text.trim(),
        'description': _descCtrl.text.trim(),
        'amount': double.tryParse(_amountCtrl.text.trim()) ?? 0.0,
        'paidAmount': 0.0,
        'paymentMode': '',
        'receiptUrl': url,
        'status': 'pending_admin',
        'createdAt': FieldValue.serverTimestamp(),
      });

      _titleCtrl.clear();
      _amountCtrl.clear();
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
            headers: ['Date & Time', 'Title', 'Claimed', 'Paid', 'Status'],
            data: docs.map((doc) {
              final d = doc.data() as ExpenseRecord;
              final ts = d['createdAt'] as Timestamp?;
              return [
                formatDateTime(ts),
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
    return Scaffold(
      appBar: AppBar(
        title:
            Text('${widget.userData['department']} - ${widget.userData['name']}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => FirebaseAuth.instance.signOut(),
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot>(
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
                const Text(
                  'Mera Colorful Expense Dashboard',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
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
                const SizedBox(height: 12),
                GraphicalBreakdownCard(
                  heading: 'Mera Expense Status Graph',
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
                TextField(
                  controller: _titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Expense Title (e.g., Stationery)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _amountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Amount (Rs)',
                    border: OutlineInputBorder(),
                  ),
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
                      final dateStr = formatDateTime(ts);
                      return Card(
                        child: ListTile(
                          title: Text(
                            '${d['title']} - Rs.${d['amount']}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            '$dateStr\nStatus: ${d['status'].toString().toUpperCase()} | Paid: Rs.${d['paidAmount']}',
                          ),
                          isThreeLine: true,
                          trailing: IconButton(
                            icon: const Icon(Icons.receipt_long,
                                color: Colors.green),
                            onPressed: () => showReceiptDialog(
                              context,
                              d['receiptUrl'].toString(),
                              d['title'].toString(),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          );
        },
      ),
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
      const AdminDepartmentWiseViewTab(),
      const AdminDepartmentsTab(),
      const AdminUsersTab(),
      const AdminReportsTab(),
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

// ---------- TAB 1: COLORFUL GRAPHICAL DASHBOARD & APPROVALS ----------
class AdminApprovalsAndDashboardTab extends StatelessWidget {
  const AdminApprovalsAndDashboardTab({super.key});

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
        final Map<String, double> deptTotals = {};
        final now = DateTime.now();

        for (var doc in docs) {
          final data = doc.data() as ExpenseRecord;
          final amt = ((data['amount'] ?? 0) as num).toDouble();
          final paid = ((data['paidAmount'] ?? 0) as num).toDouble();
          final dept = (data['department'] ?? 'Other').toString();

          deptTotals[dept] = (deptTotals[dept] ?? 0) + amt;
          totalPaid += paid;
          if (data['status'] == 'pending_admin') {
            pendingTotal += amt;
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
              const SizedBox(height: 12),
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
              const SizedBox(height: 14),
              const Text(
                'Recent Expense Requests',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: docs.length,
                itemBuilder: (context, i) {
                  final doc = docs[i];
                  final d = doc.data() as ExpenseRecord;
                  final ts = d['createdAt'] as Timestamp?;
                  return Card(
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${d['title']} - Rs.${d['amount']}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          Text('By: ${d['userName']} (${d['department']})'),
                          Text(
                            'Time: ${formatDateTime(ts)}',
                            style: const TextStyle(
                                fontSize: 12, color: Colors.black54),
                          ),
                          Text(
                              'Status: ${d['status']} | Paid: Rs.${d['paidAmount']} (${d['paymentMode']})'),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              TextButton.icon(
                                icon: const Icon(Icons.receipt),
                                label: const Text('View / Download Receipt'),
                                onPressed: () => showReceiptDialog(
                                  context,
                                  d['receiptUrl'].toString(),
                                  '${d['department']}_${d['title']}',
                                ),
                              ),
                              if (d['status'] == 'pending_admin') ...[
                                ElevatedButton(
                                  onPressed: () => doc.reference
                                      .update({'status': 'approved_admin'}),
                                  child: const Text('Approve'),
                                ),
                                OutlinedButton(
                                  onPressed: () => doc.reference
                                      .update({'status': 'rejected'}),
                                  child: const Text('Reject'),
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

// ---------- TAB 2: DEPARTMENT-WISE ALL REQUESTS & RECEIPT DOWNLOAD ----------
class AdminDepartmentWiseViewTab extends StatefulWidget {
  const AdminDepartmentWiseViewTab({super.key});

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
                    .map((d) =>
                        DropdownMenuItem<String>(value: d, child: Text(d)))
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
                    color: Colors.blue.shade50,
                    child: ListTile(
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
                            child:
                                Text('Is department mein abhi koi request nahi hai.'),
                          )
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (context, i) {
                              final d = filtered[i].data() as ExpenseRecord;
                              final ts = d['createdAt'] as Timestamp?;
                              final dtStr = formatDateTime(ts);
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
                                  trailing: IconButton(
                                    icon: const Icon(Icons.download_for_offline,
                                        color: Colors.green, size: 30),
                                    tooltip: 'View & Download Receipt',
                                    onPressed: () => showReceiptDialog(
                                      context,
                                      d['receiptUrl'].toString(),
                                      '${d['department']}_${d['title']}',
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

// ---------- TAB 3: DYNAMIC DEPARTMENTS TAB ----------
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
                    labelText: 'Naya Department Naam',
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
                      child: Text('Abhi koi department add nahi kiya gaya hai.'));
                }
                return ListView.builder(
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final doc = docs[i];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.business),
                        title: Text(doc['name'].toString()),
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

// ---------- TAB 4: ADMIN USER CREATION & PASSWORD RESET ----------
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
  bool _creating = false;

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
      });
      _nameCtrl.clear();
      _emailCtrl.clear();
      _passCtrl.clear();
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
          const SizedBox(height: 10),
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
            child: ElevatedButton(
              onPressed: _creating ? null : _createUser,
              child: _creating
                  ? const CircularProgressIndicator()
                  : const Text('Create User ID'),
            ),
          ),
          const Divider(height: 30),
          const Text(
            'All Users (Password Reset Control)',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance.collection('users').snapshots(),
            builder: (context, snap) {
              if (!snap.hasData) return const CircularProgressIndicator();
              return ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: snap.data!.docs.length,
                itemBuilder: (context, i) {
                  final u = snap.data!.docs[i].data() as ExpenseRecord;
                  return ListTile(
                    title: Text('${u['name']} (${u['role']})'),
                    subtitle: Text('${u['department']} | ${u['email']}'),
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

// ---------- TAB 5: REPORTS VIEW + DOWNLOAD WITH LETTERHEAD ----------
class AdminReportsTab extends StatefulWidget {
  const AdminReportsTab({super.key});

  @override
  State<AdminReportsTab> createState() => _AdminReportsTabState();
}

class _AdminReportsTabState extends State<AdminReportsTab> {
  String _filterType = 'Daily';
  String _selectedDept = 'All';

  List<ExpenseRecord> _filterDocs(List<QueryDocumentSnapshot> docs) {
    final now = DateTime.now();
    final sevenDaysAgo = now.subtract(const Duration(days: 7));

    return docs.map((e) => e.data() as ExpenseRecord).where((d) {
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
    final title = '$_filterType Expense Report ($_selectedDept)';
    var excel = xl.Excel.createExcel();
    xl.Sheet sheet = excel['Expenses'];
    appendExcelLetterhead(sheet, title);

    sheet.appendRow([
      xl.TextCellValue('Date & Time'),
      xl.TextCellValue('Department'),
      xl.TextCellValue('Employee'),
      xl.TextCellValue('Title'),
      xl.TextCellValue('Claimed Amount'),
      xl.TextCellValue('Paid Amount'),
      xl.TextCellValue('Status'),
    ]);

    for (var d in data) {
      final ts = d['createdAt'] as Timestamp?;
      sheet.appendRow([
        xl.TextCellValue(formatDateTime(ts)),
        xl.TextCellValue((d['department'] ?? '').toString()),
        xl.TextCellValue((d['userName'] ?? '').toString()),
        xl.TextCellValue((d['title'] ?? '').toString()),
        xl.DoubleCellValue(((d['amount'] ?? 0) as num).toDouble()),
        xl.DoubleCellValue(((d['paidAmount'] ?? 0) as num).toDouble()),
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
    final title = '$_filterType Expense Report ($_selectedDept)';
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
    final title = '$_filterType Expense Report ($_selectedDept)';
    final buffer = StringBuffer(csvLetterheadHeader(title));
    buffer.writeln('Date & Time,Department,Employee,Title,Claimed,Paid,Status');
    for (var d in data) {
      final ts = d['createdAt'] as Timestamp?;
      buffer.writeln(
          '"${formatDateTime(ts)}","${d['department']}","${d['userName']}","${d['title']}",${d['amount']},${d['paidAmount']},${d['status']}');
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
        final List<ExpenseRecord> filteredData = expSnap.hasData
            ? _filterDocs(expSnap.data!.docs)
            : <ExpenseRecord>[];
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
                            itemCount: filteredData.length,
                            itemBuilder: (context, i) {
                              final d = filteredData[i];
                              final ts = d['createdAt'] as Timestamp?;
                              return ListTile(
                                dense: true,
                                title: Text(
                                    '${d['title']} (${d['department']}) - Rs.${d['amount']}'),
                                subtitle: Text(
                                    '${d['userName']} | ${formatDateTime(ts)} | ${d['status']}'),
                                trailing: IconButton(
                                  icon: const Icon(Icons.receipt, size: 20),
                                  onPressed: () => showReceiptDialog(
                                    context,
                                    d['receiptUrl'].toString(),
                                    d['title'].toString(),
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

// ==================== ACCOUNTANT SCREEN ====================
class AccountantHomeScreen extends StatelessWidget {
  final ExpenseRecord userData;
  const AccountantHomeScreen({super.key, required this.userData});

  void _showPaymentDialog(BuildContext context, DocumentSnapshot doc) {
    final d = doc.data() as ExpenseRecord;
    final paidCtrl = TextEditingController(text: d['amount'].toString());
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
                'paymentMode': mode,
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('RPAM Accounts - Approved Bills'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => FirebaseAuth.instance.signOut(),
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('expenses')
            .where('status', whereIn: ['approved_admin', 'paid'])
            .snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final docs = snap.data!.docs;
          if (docs.isEmpty) {
            return const Center(
                child: Text('Koi Admin-approved bill pending nahi hai.'));
          }

          return ListView.builder(
            itemCount: docs.length,
            itemBuilder: (context, i) {
              final doc = docs[i];
              final d = doc.data() as ExpenseRecord;
              final ts = d['createdAt'] as Timestamp?;
              final isPaid = d['status'] == 'paid';

              return Card(
                margin: const EdgeInsets.all(10),
                child: ListTile(
                  title: Text('${d['title']} - Rs.${d['amount']}'),
                  subtitle: Text(
                    '${d['userName']} (${d['department']}) | ${formatDateTime(ts)}\nStatus: ${isPaid ? "PAID Rs.${d['paidAmount']} (${d['paymentMode']})" : "APPROVED BY ADMIN"}',
                  ),
                  isThreeLine: true,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.receipt),
                        onPressed: () => showReceiptDialog(
                          context,
                          d['receiptUrl'].toString(),
                          '${d['department']}_${d['title']}',
                        ),
                      ),
                      if (!isPaid)
                        ElevatedButton(
                          onPressed: () => _showPaymentDialog(context, doc),
                          child: const Text('Pay'),
                        ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
