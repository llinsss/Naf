import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../shared/theme/app_theme.dart';

/// Supply chain actors (distributor, wholesaler, pharmacy) scan a pack QR
/// and relay a transferInSupplyChain call to the backend.
class SupplyScanScreen extends StatefulWidget {
  const SupplyScanScreen({super.key});

  @override
  State<SupplyScanScreen> createState() => _SupplyScanScreenState();
}

class _SupplyScanScreenState extends State<SupplyScanScreen> {
  final MobileScannerController _ctrl = MobileScannerController();
  bool _scanning = true;
  String _role = 'Distributor';
  final _locationCtrl = TextEditingController();

  static const _queueKey   = 'transfer_queue';
  static const _relayUrl   =
      'https://us-central1-nafchain.cloudfunctions.net/relayTransfer';

  // ── QR detection ────────────────────────────────────────────────────────────
  void _onDetect(BarcodeCapture capture) async {
    if (!_scanning) return;
    final code = capture.barcodes.firstOrNull?.rawValue;
    if (code == null) return;

    final tokenId = BigInt.tryParse(code);
    if (tokenId == null) {
      _showSnack('Invalid QR code', isError: true);
      return;
    }

    setState(() => _scanning = false);
    _ctrl.stop();
    await _showTransferDialog(tokenId);
  }

  // ── Confirm dialog ───────────────────────────────────────────────────────────
  Future<void> _showTransferDialog(BigInt tokenId) async {
    // Local copy so dialog mutations don't require setState on parent
    String dialogRole = _role;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Confirm Transfer'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Token: ${tokenId.toString().substring(0, 14)}…',
                  style: const TextStyle(
                      fontFamily: 'monospace', fontSize: 13)),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                value: dialogRole,
                decoration:
                    const InputDecoration(labelText: 'Your Role'),
                items: ['Distributor', 'Wholesaler', 'Pharmacy']
                    .map((r) =>
                        DropdownMenuItem(value: r, child: Text(r)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDlg(() => dialogRole = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _locationCtrl,
                decoration: const InputDecoration(
                    labelText: 'Location',
                    hintText: 'e.g. Lagos Central Warehouse'),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            ElevatedButton(
                onPressed: () {
                  _role = dialogRole;
                  Navigator.pop(ctx, true);
                },
                child: const Text('Transfer')),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      await _transfer(tokenId);
    }

    // Resume scanning
    setState(() => _scanning = true);
    _ctrl.start();
  }

  // ── Send transfer to backend relay ──────────────────────────────────────────
  Future<void> _transfer(BigInt tokenId) async {
    final location = _locationCtrl.text.trim().isEmpty
        ? '$_role Location'
        : _locationCtrl.text.trim();

    // Payload matches the updated relayTransfer Cloud Function signature:
    // { tokenId, toAddress, location, notes }
    // toAddress is the relay wallet on the backend for MVP;
    // in production pass the actor's own wallet address.
    final payload = {
      'tokenId':   tokenId.toString(),
      'toAddress': '', // backend fills this from its own wallet for MVP
      'location':  location,
      'notes':     'Received by $_role',
    };

    try {
      final response = await http
          .post(
            Uri.parse(_relayUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        _showSnack('Transfer recorded on blockchain ✓');
      } else {
        await _enqueue(payload);
        _showSnack('Server error — queued for retry');
      }
    } catch (_) {
      await _enqueue(payload);
      _showSnack('Offline — queued for sync');
    }
  }

  // ── Offline queue ────────────────────────────────────────────────────────────
  Future<void> _enqueue(Map<String, dynamic> payload) async {
    final prefs = await SharedPreferences.getInstance();
    final raw   = prefs.getString(_queueKey);
    final queue = raw != null
        ? (jsonDecode(raw) as List).cast<Map<String, dynamic>>()
        : <Map<String, dynamic>>[];
    queue.add({...payload, 'queuedAt': DateTime.now().toIso8601String()});
    await prefs.setString(_queueKey, jsonEncode(queue));
  }

  Future<void> _syncQueue() async {
    final prefs = await SharedPreferences.getInstance();
    final raw   = prefs.getString(_queueKey);
    if (raw == null) {
      _showSnack('No pending transfers');
      return;
    }
    final queue     = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
    final remaining = <Map<String, dynamic>>[];
    int synced      = 0;

    for (final item in queue) {
      try {
        final res = await http
            .post(
              Uri.parse(_relayUrl),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(item),
            )
            .timeout(const Duration(seconds: 10));
        if (res.statusCode == 200) {
          synced++;
        } else {
          remaining.add(item);
        }
      } catch (_) {
        remaining.add(item);
      }
    }

    if (remaining.isEmpty) {
      await prefs.remove(_queueKey);
    } else {
      await prefs.setString(_queueKey, jsonEncode(remaining));
    }
    _showSnack('Synced $synced. ${remaining.length} still pending.');
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: isError ? NafColors.error : NafColors.green,
    ));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _locationCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Supply Chain Scan'),
        leading: BackButton(onPressed: () => Navigator.of(context).pop()),
        actions: [
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: 'Sync offline queue',
            onPressed: _syncQueue,
          ),
          IconButton(
            icon: const Icon(Icons.flashlight_on),
            onPressed: () => _ctrl.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(controller: _ctrl, onDetect: _onDetect),
          // Viewfinder overlay
          Center(
            child: Container(
              width: 260,
              height: 260,
              decoration: BoxDecoration(
                border: Border.all(color: NafColors.green, width: 3),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
          // Role indicator chip
          Positioned(
            top: 16,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text('Role: $_role',
                    style: const TextStyle(
                        color: Colors.white, fontSize: 13)),
              ),
            ),
          ),
          // Bottom hint
          Positioned(
            bottom: 40,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: const Text(
                  'Scan pack QR to record custody transfer',
                  style: TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
