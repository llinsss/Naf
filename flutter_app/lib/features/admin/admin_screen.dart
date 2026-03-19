import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../../shared/theme/app_theme.dart';

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('NAFDAC Dashboard'),
        leading: BackButton(onPressed: () => context.go('/')),
        bottom: TabBar(
          controller: _tabs,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          indicatorColor: Colors.white,
          tabs: const [
            Tab(text: 'Batches'),
            Tab(text: 'Suspicious'),
            Tab(text: 'Recalls'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: const [
          _BatchesTab(),
          _SuspiciousTab(),
          _RecallsTab(),
        ],
      ),
    );
  }
}

// ─── Batches Tab ──────────────────────────────────────────────────────────────
class _BatchesTab extends StatelessWidget {
  const _BatchesTab();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('batches')
          .orderBy('createdAt', descending: true)
          .limit(50)
          .snapshots(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snap.data?.docs ?? [];
        if (docs.isEmpty) {
          return const Center(child: Text('No batches registered yet'));
        }
        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: docs.length,
          itemBuilder: (_, i) {
            final d = docs[i].data() as Map<String, dynamic>;
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: NafColors.green.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.medication, color: NafColors.green),
                ),
                title: Text(d['drugName'] ?? '—',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('${d['nafdacNumber']} • ${d['packCount']} packs'),
                trailing: _ApproveButton(batchId: docs[i].id, approved: d['approved'] == true),
              ),
            );
          },
        );
      },
    );
  }
}

class _ApproveButton extends StatelessWidget {
  final String batchId;
  final bool approved;
  const _ApproveButton({required this.batchId, required this.approved});

  @override
  Widget build(BuildContext context) {
    if (approved) {
      return const Chip(
        label: Text('Approved', style: TextStyle(color: Colors.white, fontSize: 12)),
        backgroundColor: NafColors.green,
      );
    }
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        minimumSize: const Size(80, 32),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        textStyle: const TextStyle(fontSize: 12),
      ),
      onPressed: () async {
        await FirebaseFirestore.instance
            .collection('batches')
            .doc(batchId)
            .update({'approved': true});
        // In production: also call smart contract approveBatch via backend
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Batch approved'), backgroundColor: NafColors.green),
        );
      },
      child: const Text('Approve'),
    );
  }
}

// ─── Suspicious Scans Tab ─────────────────────────────────────────────────────
class _SuspiciousTab extends StatelessWidget {
  const _SuspiciousTab();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('suspicious_scans')
          .orderBy('timestamp', descending: true)
          .limit(100)
          .snapshots(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snap.data?.docs ?? [];
        if (docs.isEmpty) {
          return const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.check_circle, color: NafColors.green, size: 48),
                SizedBox(height: 12),
                Text('No suspicious scans', style: TextStyle(fontSize: 16)),
              ],
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: docs.length,
          itemBuilder: (_, i) {
            final d = docs[i].data() as Map<String, dynamic>;
            final ts = (d['timestamp'] as Timestamp?)?.toDate();
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(Icons.warning_amber, color: NafColors.warning),
                title: Text('Token: ${(d['tokenId'] as String? ?? '').substring(0, 12)}...'),
                subtitle: Text(ts != null ? DateFormat('dd MMM yyyy HH:mm').format(ts) : '—'),
                trailing: Text(d['location'] ?? ''),
              ),
            );
          },
        );
      },
    );
  }
}

// ─── Recalls Tab ──────────────────────────────────────────────────────────────
class _RecallsTab extends StatelessWidget {
  const _RecallsTab();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('recalls')
          .orderBy('recalledAt', descending: true)
          .snapshots(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snap.data?.docs ?? [];
        if (docs.isEmpty) {
          return const Center(child: Text('No active recalls'));
        }
        return ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: docs.length,
          itemBuilder: (_, i) {
            final d = docs[i].data() as Map<String, dynamic>;
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(Icons.block, color: NafColors.error),
                title: Text(d['drugName'] ?? '—',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('Batch: ${d['batchId']} • ${d['reason']}'),
                trailing: const Icon(Icons.chevron_right),
              ),
            );
          },
        );
      },
    );
  }
}
