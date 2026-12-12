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
// import 'firebase_options.dart'; // flutterfire configure ke baad uncomment karein

const String cloudinaryCloudName = "gkzl6iaj";
const String cloudinaryUploadPreset = "lj2fcpqk";

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    // options: DefaultFirebaseOptions.currentPlatform,
  );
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
        if (!snapshot.hasData) {
          return const LoginScreen();
        }
        return FutureBuilder<DocumentSnapshot>(
          future: FirebaseFirestore.instance.collection('users').doc(snapshot.data!.uid).get(),
          builder: (context, userDoc) {
            if (!userDoc.hasData) {
              return const Scaffold(body: Center(child: CircularProgressIndicator()));
            }
            if (!userDoc.data!.exists) {
              return const LoginScreen();
            }
            final data = userDoc.data!.data() as Map<String, dynamic>;
            final role = data['role'] ?? 'employee';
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
    final jsonMap = json.decode(resStr);
    return jsonMap['secure_url'];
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
        'amount': double.parse(_amountCtrl.text.trim()),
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
        title: Text('${widget.userData['department']} - ${widget.userData['name']}'),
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
                        subtitle: Text('Status: ${d['status'].toString().toUpperCase()} | Paid: ₹${d['paidAmount']}'),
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
        final now = DateTime.now();
        for (var doc in docs) {
          final data = doc.data() as Map<String, dynamic>;
          final ts = data['createdAt'] as Timestamp?;
          if (ts != null) {
            final dt = ts.toDate();
            if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
              todayTotal += (data['amount'] ?? 0).toDouble();
            }
          }
        }

        return Column(
          children: [
            Card(
              margin: const EdgeInsets.all(12),
              color: Colors.green.shade50,
              child: ListTile(
                title: const Text("Aaj Ka Total Kharcha (Today's Expense)", style: TextStyle(fontWeight: FontWeight.bold)),
                trailing: Text('₹${todayTotal.toStringAsFixed(2)}',
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.green)),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: docs.length,
                itemBuilder: (context, i) {
                  final doc = docs[i];
                  final d = doc.data() as Map<String, dynamic>;
                  return Card(
                    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${d['title']} - ₹${d['amount']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          Text('By: ${d['userName']} (${d['department']})'),
                          Text('Status: ${d['status']} | Paid: ₹${d['paidAmount']} (${d['paymentMode']})'),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              TextButton.icon(
                                icon: const Icon(Icons.receipt),
                                label: const Text('View Receipt'),
                                onPressed: () => showDialog(
                                  context: context,
                                  builder: (_) => Dialog(child: Image.network(d['receiptUrl'])),
                                ),
                              ),
                              if (d['status'] == 'pending_admin') ...[
                                ElevatedButton(
                                  onPressed: () => doc.reference.update({'status': 'approved_admin'}),
                                  child: const Text('Approve'),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton(
                                  onPressed: () => doc.reference.update({'status': 'rejected'}),
                                  child: const Text('Reject'),
                                ),
                              ]
                            ],
                          )
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------- TAB 2: DYNAMIC DEPARTMENTS TAB (MANUALLY ADD/DELETE) ----------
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
              )
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('departments').orderBy('name').snapshots(),
              builder: (context, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final docs = snap.data!.docs;
                if (docs.isEmpty) return const Center(child: Text('Abhi koi department add nahi kiya gaya hai.'));
                return ListView.builder(
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final doc = docs[i];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.business),
                        title: Text(doc['name']),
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

// ---------- TAB 3: ADMIN USER CREATION & PASSWORD RESET ----------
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
    if (_nameCtrl.text.isEmpty || _emailCtrl.text.isEmpty || _passCtrl.text.length < 6 || _selectedDept == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sabhi details aur min 6-digit password bharein')),
      );
      return;
    }
    setState(() => _creating = true);
    FirebaseApp? tempApp;
    try {
      tempApp = await Firebase.initializeApp(name: 'TempCreate', options: Firebase.app().options);
      final cred = await FirebaseAuth.instanceFor(app: tempApp).createUserWithEmailAndPassword(
        email: _emailCtrl.text.trim(),
        password: _passCtrl.text.trim(),
      );
      await FirebaseFirestore.instance.collection('users').doc(cred.user!.uid).set({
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
          const SnackBar(content: Text('Account Created Successfully!'), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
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
          const Text('Naya Employee / Accountant Banayein', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Full Name', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _emailCtrl, decoration: const InputDecoration(labelText: 'Email ID', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _passCtrl, decoration: const InputDecoration(labelText: 'Initial Password', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance.collection('departments').orderBy('name').snapshots(),
            builder: (context, snap) {
              final depts = snap.data?.docs.map((d) => d['name'].toString()).toList() ?? [];
              return DropdownButtonFormField<String>(
                value: depts.contains(_selectedDept) ? _selectedDept : null,
                decoration: const InputDecoration(labelText: 'Select Department', border: OutlineInputBorder()),
                items: depts.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(),
                onChanged: (v) => setState(() => _selectedDept = v),
              );
            },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: _selectedRole,
            decoration: const InputDecoration(labelText: 'Role', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'employee', child: Text('Normal Employee')),
              DropdownMenuItem(value: 'accountant', child: Text('Accountant')),
            ],
            onChanged: (v) => setState(() => _selectedRole = v!),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _creating ? null : _createUser,
              child: _creating ? const CircularProgressIndicator() : const Text('Create User ID'),
            ),
          ),
          const Divider(height: 30),
          const Text('All Users (Password Reset Control)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance.collection('users').snapshots(),
            builder: (context, snap) {
              if (!snap.hasData) return const CircularProgressIndicator();
              return ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: snap.data!.docs.length,
                itemBuilder: (context, i) {
                  final u = snap.data!.docs[i].data() as Map<String, dynamic>;
                  return ListTile(
                    title: Text('${u['name']} (${u['role']})'),
                    subtitle: Text('${u['department']} | ${u['email']}'),
                    trailing: TextButton(
                      child: const Text('Reset Pass'),
                      onPressed: () async {
                        await FirebaseAuth.instance.sendPasswordResetEmail(email: u['email']);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Password reset link ${u['email']} par bhej diya gaya hai')),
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

// ---------- TAB 4: REPORTS GENERATOR (PDF, EXCEL, CSV) ----------
class AdminReportsTab extends StatefulWidget {
  const AdminReportsTab({super.key});

  @override
  State<AdminReportsTab> createState() => _AdminReportsTabState();
}

class _AdminReportsTabState extends State<AdminReportsTab> {
  String _filterType = 'All';
  String? _selectedDept;

  Future<List>> _fetchFilteredExpenses() async {
    final snap = await FirebaseFirestore.instance.collection('expenses').orderBy('createdAt', descending: true).get();
    final now = DateTime.now();
    return snap.docs.map((e) => e.data()).where((d) {
      if (_selectedDept != null && _selectedDept != 'All' && d['department'] != _selectedDept) return false;
      final ts = d['createdAt'] as Timestamp?;
      if (ts == null) return true;
      final dt = ts.toDate();
      if (_filterType == 'Today') {
        return dt.year == now.year && dt.month == now.month && dt.day == now.day;
      } else if (_filterType == 'Monthly') {
        return dt.year == now.year && dt.month == now.month;
      }
      return true;
    }).toList();
  }

  Future<void> _exportExcel() async {
    final data = await _fetchFilteredExpenses();
    var excel = xl.Excel.createExcel();
    xl.Sheet sheet = excel['Expenses'];
    sheet.appendRow([
      xl.TextCellValue('Date'),
      xl.TextCellValue('Department'),
      xl.TextCellValue('Employee'),
      xl.TextCellValue('Title'),
      xl.TextCellValue('Claimed Amount'),
      xl.TextCellValue('Paid Amount'),
      xl.TextCellValue('Status'),
    ]);

    for (var d in data) {
      final dt = (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now();
      sheet.appendRow([
        xl.TextCellValue(DateFormat('dd-MM-yyyy').format(dt)),
        xl.TextCellValue(d['department'] ?? ''),
        xl.TextCellValue(d['userName'] ?? ''),
        xl.TextCellValue(d['title'] ?? ''),
        xl.DoubleCellValue((d['amount'] ?? 0).toDouble()),
        xl.DoubleCellValue((d['paidAmount'] ?? 0).toDouble()),
        xl.TextCellValue(d['status'] ?? ''),
      ]);
    }

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/RPAM_Expenses_Report.xlsx');
    await file.writeAsBytes(excel.encode()!);
    await Share.shareXFiles([XFile(file.path)], text: 'RPAM Expenses Manager - Excel Report');
  }

  Future<void> _exportPdf() async {
    final data = await _fetchFilteredExpenses();
    final pdf = pw.Document();
    pdf.addPage(
      pw.MultiPage(
        build: (context) => [
          pw.Header(level: 0, child: pw.Text('RPAM Expenses Manager - Report ($_filterType)')),
          pw.TableHelper.fromTextArray(
            headers: ['Date', 'Dept', 'Employee', 'Title', 'Amount', 'Paid', 'Status'],
            data: data.map((d) {
              final dt = (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now();
              return [
                DateFormat('dd/MM/yy').format(dt),
                d['department'],
                d['userName'],
                d['title'],
                'Rs.${d['amount']}',
                'Rs.${d['paidAmount']}',
                d['status'],
              ];
            }).toList(),
          ),
        ],
      ),
    );
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/RPAM_Expenses_Report.pdf');
    await file.writeAsBytes(await pdf.save());
    await Share.shareXFiles([XFile(file.path)], text: 'RPAM Expenses Manager - PDF Report');
  }

  Future<void> _exportCsv() async {
    final data = await _fetchFilteredExpenses();
    final buffer = StringBuffer('Date,Department,Employee,Title,Claimed,Paid,Status\n');
    for (var d in data) {
      final dt = (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now();
      buffer.writeln(
          '${DateFormat('dd-MM-yyyy').format(dt)},"${d['department']}","${d['userName']}","${d['title']}",${d['amount']},${d['paidAmount']},${d['status']}');
    }
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/RPAM_Expenses_Report.csv');
    await file.writeAsString(buffer.toString());
    await Share.shareXFiles([XFile(file.path)], text: 'RPAM Expenses Manager - CSV Report');
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          DropdownButtonFormField<String>(
            value: _filterType,
            decoration: const InputDecoration(labelText: 'Time Period', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'All', child: Text('All Time')),
              DropdownMenuItem(value: 'Today', child: Text("Today's Report")),
              DropdownMenuItem(value: 'Monthly', child: Text('Current Month Report')),
            ],
            onChanged: (v) => setState(() => _filterType = v!),
          ),
          const SizedBox(height: 12),
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance.collection('departments').orderBy('name').snapshots(),
            builder: (context, snap) {
              final depts = ['All', ...(snap.data?.docs.map((d) => d['name'].toString()).toList() ?? [])];
              return DropdownButtonFormField<String>(
                value: _selectedDept ?? 'All',
                decoration: const InputDecoration(labelText: 'Filter by Department', border: OutlineInputBorder()),
                items: depts.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(),
                onChanged: (v) => setState(() => _selectedDept = v),
              );
            },
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              onPressed: _exportPdf,
              icon: const Icon(Icons.picture_as_pdf),
              label: const Text('Download / Share PDF Report'),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              onPressed: _exportExcel,
              icon: const Icon(Icons.table_chart),
              label: const Text('Download / Share Excel (.xlsx) Report'),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton.icon(
              onPressed: _exportCsv,
              icon: const Icon(Icons.text_snippet),
              label: const Text('Download / Share CSV Report'),
            ),
          ),
        ],
      ),
    );
  }
}

// ==================== ACCOUNTANT SCREEN ====================
class AccountantHomeScreen extends StatelessWidget {
  final Map<String, dynamic> userData;
  const AccountantHomeScreen({super.key, required this.userData});

  void _showPaymentDialog(BuildContext context, DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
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
              decoration: const InputDecoration(labelText: 'Paid Amount (₹)'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: mode,
              items: const [
                DropdownMenuItem(value: 'UPI / Bank Transfer', child: Text('UPI / Bank Transfer')),
                DropdownMenuItem(value: 'Cash', child: Text('Cash')),
                DropdownMenuItem(value: 'Cheque', child: Text('Cheque')),
              ],
              onChanged: (v) => mode = v!,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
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
          IconButton(icon: const Icon(Icons.logout), onPressed: () => FirebaseAuth.instance.signOut())
        ],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('expenses')
            .where('status', whereIn: ['approved_admin', 'paid'])
            .snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final docs = snap.data!.docs;
          if (docs.isEmpty) return const Center(child: Text('Koi Admin-approved bill pending nahi hai.'));

          return ListView.builder(
            itemCount: docs.length,
            itemBuilder: (context, i) {
              final doc = docs[i];
              final d = doc.data() as Map<String, dynamic>;
              final isPaid = d['status'] == 'paid';

              return Card(
                margin: const EdgeInsets.all(10),
                child: ListTile(
                  title: Text('${d['title']} - ₹${d['amount']}'),
                  subtitle: Text('${d['userName']} (${d['department']})\nStatus: ${isPaid ? "PAID ₹${d['paidAmount']} (${d['paymentMode']})" : "APPROVED BY ADMIN"}'),
                  isThreeLine: true,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.receipt),
                        onPressed: () => showDialog(
                          context: context,
                          builder: (_) => Dialog(child: Image.network(d['receiptUrl'])),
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
