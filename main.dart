import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart' as xl;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

const String cloudinaryCloudName = "YAHAN_APNA_CLOUD_NAME_LIKHEIN";
const String cloudinaryUploadPreset = "YAHAN_APNA_PRESET_LIKHEIN";

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  runApp(const RpamExpenseApp());
}

class RpamExpenseApp extends StatelessWidget {
  const RpamExpenseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RPAM Expenses Manager',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1B5E20)),
        useMaterial3: true,
      ),
      home: const AuthGate(),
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
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (!snapshot.hasData || snapshot.data == null) {
          return const LoginScreen();
        }
        return FutureBuilder<DocumentSnapshot>(
          future: FirebaseFirestore.instance.collection('users').doc(snapshot.data!.uid).get(),
          builder: (context, userDoc) {
            if (userDoc.connectionState == ConnectionState.waiting) {
              return const Scaffold(body: Center(child: CircularProgressIndicator()));
            }
            if (!userDoc.hasData || !userDoc.data!.exists) {
              return const LoginScreen();
            }
            final data = userDoc.data!.data() as Map<String, dynamic>;
            final role = (data['role'] ?? 'employee').toString();
            if (role == 'admin') return AdminHomeScreen(adminData: data);
            if (role == 'accountant') return AccountantHomeScreen(userData: data);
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
          SnackBar(content: Text(e.message ?? 'Login Failed'), backgroundColor: Colors.red),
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
              const Icon(Icons.account_balance_wallet, size: 72, color: Color(0xFF1B5E20)),
              const SizedBox(height: 12),
              const Text('RPAM Expenses Manager',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 24),
              TextField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email ID', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _passCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: _loading ? null : _login,
                  child: _loading ? const CircularProgressIndicator() : const Text('Login'),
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
  final targetPath = '${dir.path}/rpam_receipt_${DateTime.now().millisecondsSinceEpoch}.jpg';

  final compressed = await FlutterImageCompress.compressAndGetFile(
    rawFile.absolute.path,
    targetPath,
    quality: 65,
    minWidth: 1024,
    minHeight: 1024,
  );
  if (compressed == null) return null;

  final uri = Uri.parse('https://api.cloudinary.com/v1_1/$cloudinaryCloudName/image/upload');
  final request = http.MultipartRequest('POST', uri)
    ..fields['upload_preset'] = cloudinaryUploadPreset
    ..files.add(await http.MultipartFile.fromPath('file', compressed.path));

  final response = await request.send();
  if (response.statusCode == 200) {
    final resStr = await response.stream.bytesToString();
    final jsonMap = json.decode(resStr) as Map<String, dynamic>;
    return jsonMap['secure_url']?.toString();
  }
  return null;
}

// ==================== EMPLOYEE SCREEN ====================
class EmployeeHomeScreen extends StatefulWidget {
  final Map<String, dynamic> userData;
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
    if (_titleCtrl.text.isEmpty || _amountCtrl.text.isEmpty || _receiptImage == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Title, Amount aur Receipt Photo zaroori hai')),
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
          const SnackBar(content: Text('Expense submitted to Admin!'), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.userData['department']} -${widget.userData['name']}'),
        actions: [
          IconButton(icon: const Icon(Icons.logout), onPressed: () => FirebaseAuth.instance.signOut())
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Naya Expense Upload Karein', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(controller: _titleCtrl, decoration: const InputDecoration(labelText: 'Expense Title (e.g., Stationery)', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: _amountCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount (₹)', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: _descCtrl, decoration: const InputDecoration(labelText: 'Details / Note', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ElevatedButton.icon(onPressed: () => _pickReceipt(ImageSource.camera), icon: const Icon(Icons.camera_alt), label: const Text('Camera')),
                OutlinedButton.icon(onPressed: () => _pickReceipt(ImageSource.gallery), icon: const Icon(Icons.photo_library), label: const Text('Gallery')),
                if (_receiptImage != null) const Text('Receipt Selected ✓', style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                onPressed: _submitting ? null : _submitExpense,
                child: _submitting ? const CircularProgressIndicator() : const Text('Submit Expense'),
              ),
            ),
            const Divider(height: 32),
            const Text('Meri Purani Requests', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('expenses')
                  .where('userId', isEqualTo: widget.userData['uid'])
                  .snapshots(),
              builder: (context, snap) {
                if (!snap.hasData) return const CircularProgressIndicator();
                final docs = snap.data!.docs;
                return ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final d = docs[i].data() as Map<String, dynamic>;
                    return Card(
                      child: ListTile(
                        title: Text('${d['title']} - ₹${d['amount']}'),
                        subtitle: Text('Status: ${d['status'].toString().toUpperCase()} \vert{} Paid: ₹${d['paidAmount']}'),
                      ),
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ==================== ADMIN SCREEN ====================
class AdminHomeScreen extends StatefulWidget {
  final Map<String, dynamic> adminData;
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
      const AdminDepartmentsTab(),
      const AdminUsersTab(),
      const AdminReportsTab(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('RPAM Expenses Manager (Admin)'),
        actions: [
          IconButton(icon: const Icon(Icons.logout), onPressed: () => FirebaseAuth.instance.signOut())
        ],
      ),
      body: pages[_tabIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard), label: 'Approvals'),
          NavigationDestination(icon: Icon(Icons.apartment), label: 'Departments'),
          NavigationDestination(icon: Icon(Icons.people), label: 'Users'),
          NavigationDestination(icon: Icon(Icons.picture_as_pdf), label: 'Reports'),
        ],
      ),
    );
  }
}

// ---------- TAB 1: ADMIN APPROVALS & LIVE TODAY SUMMARY ----------
class AdminApprovalsAndDashboardTab extends StatelessWidget {
  const AdminApprovalsAndDashboardTab({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('expenses').orderBy('createdAt', descending: true).snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final docs = snap.data!.docs;

        double todayTotal = 0;
        final now = Date
