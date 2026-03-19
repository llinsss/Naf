import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:qr_flutter/qr_flutter.dart';
import '../../shared/theme/app_theme.dart';

class ManufacturerScreen extends StatefulWidget {
  const ManufacturerScreen({super.key});

  @override
  State<ManufacturerScreen> createState() => _ManufacturerScreenState();
}

class _ManufacturerScreenState extends State<ManufacturerScreen> {
  final _formKey        = GlobalKey<FormState>();
  final _drugNameCtrl   = TextEditingController();
  final _nafdacCtrl     = TextEditingController();
  final _batchCtrl      = TextEditingController();
  final _quantityCtrl   = TextEditingController(text: '100');
  DateTime _expiryDate  = DateTime.now().add(const Duration(days: 365));
  bool _loading         = false;
  List<String>? _tokenIds;

  static const _registerUrl =
      'https://us-central1-nafchain.cloudfunctions.net/registerBatch';

  // ── Build serial numbers ─────────────────────────────────────────────────────
  List<String> _buildSerials(String batchNumber, int count) =>
      List.generate(
          count,
          (i) =>
              '$batchNumber-${(i + 1).toString().padLeft(7, '0')}');

  // ── Submit to backend ────────────────────────────────────────────────────────
  Future<void> _registerBatch() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading  = true;
      _tokenIds = null;
    });

    final qty         = int.parse(_quantityCtrl.text.trim());
    final batchNumber = _batchCtrl.text.trim();
    final serials     = _buildSerials(batchNumber, qty);

    try {
      final response = await http
          .post(
            Uri.parse(_registerUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'serials':      serials,
              'nafdacNumber': _nafdacCtrl.text.trim(),
              'drugName':     _drugNameCtrl.text.trim(),
              'batchNumber':  batchNumber,   // matches updated backend field name
              'expiryDate':
                  (_expiryDate.millisecondsSinceEpoch ~/ 1000),
            }),
          )
          .timeout(const Duration(seconds: 120));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        setState(() =>
            _tokenIds = (data['tokenIds'] as List).cast<String>());
        _showSnack(
            'Batch registered! ${_tokenIds!.length} packs minted on-chain.');
      } else {
        _showSnack('Error: ${response.body}', isError: true);
      }
    } catch (e) {
      _showSnack('Network error: $e', isError: true);
    } finally {
      setState(() => _loading = false);
    }
  }

  void _showSnack(String msg, {bool isError = false}) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg),
        backgroundColor: isError ? NafColors.error : NafColors.green,
        duration: const Duration(seconds: 4),
      ));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Manufacturer Portal'),
        leading: BackButton(onPressed: () => context.go('/')),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Register New Batch',
                  style: TextStyle(
                      fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              const Text(
                  'Each pack gets a unique ERC-721 token on Polygon.',
                  style: TextStyle(
                      color: NafColors.textSecond, fontSize: 13)),
              const SizedBox(height: 20),

              _field(_drugNameCtrl, 'Drug Name',
                  'e.g. Panadol Extra 500mg'),
              const SizedBox(height: 12),
              _field(_nafdacCtrl, 'NAFDAC Reg. Number',
                  'e.g. A7-0001L'),
              const SizedBox(height: 12),
              _field(_batchCtrl, 'Batch Number',
                  'e.g. BATCH-2024-001'),
              const SizedBox(height: 12),
              _field(_quantityCtrl, 'Number of Packs', '100',
                  keyboardType: TextInputType.number,
                  validator: (v) {
                    final n = int.tryParse(v ?? '');
                    if (n == null || n < 1 || n > 10000) {
                      return 'Enter a number between 1 and 10,000';
                    }
                    return null;
                  }),
              const SizedBox(height: 12),

              // Expiry date picker
              InkWell(
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _expiryDate,
                    firstDate: DateTime.now()
                        .add(const Duration(days: 30)),
                    lastDate: DateTime.now()
                        .add(const Duration(days: 365 * 5)),
                  );
                  if (picked != null) {
                    setState(() => _expiryDate = picked);
                  }
                },
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Expiry Date',
                    suffixIcon: Icon(Icons.calendar_today),
                  ),
                  child: Text(
                      '${_expiryDate.day}/${_expiryDate.month}/${_expiryDate.year}'),
                ),
              ),
              const SizedBox(height: 24),

              ElevatedButton.icon(
                onPressed: _loading ? null : _registerBatch,
                icon: _loading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2))
                    : const Icon(Icons.upload),
                label: Text(_loading
                    ? 'Registering on blockchain…'
                    : 'Register Batch & Mint QR Codes'),
              ),

              // ── Results ──────────────────────────────────────────────
              if (_tokenIds != null) ...[
                const SizedBox(height: 28),
                Row(
                  children: [
                    const Text('Sample QR Codes',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16)),
                    const Spacer(),
                    Text('${_tokenIds!.length} total',
                        style: const TextStyle(
                            color: NafColors.textSecond,
                            fontSize: 13)),
                  ],
                ),
                const SizedBox(height: 12),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  children: _tokenIds!.take(4).map((id) {
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          children: [
                            Expanded(
                              child: QrImageView(
                                data: id,
                                version: QrVersions.auto,
                                eyeStyle: const QrEyeStyle(
                                  eyeShape: QrEyeShape.square,
                                  color: NafColors.greenDark,
                                ),
                                dataModuleStyle:
                                    const QrDataModuleStyle(
                                  dataModuleShape:
                                      QrDataModuleShape.circle,
                                  color: NafColors.greenDark,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${id.substring(0, 10)}…',
                              style: const TextStyle(
                                  fontSize: 10,
                                  color: NafColors.textSecond,
                                  fontFamily: 'monospace'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => _showSnack(
                      'PDF export: run generate_qr.py with the token IDs'),
                  icon: const Icon(Icons.picture_as_pdf),
                  label: const Text('Export All QR Codes (PDF)'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => _showSnack(
                      'NAFDAC approval is pending — check the Admin dashboard'),
                  icon: const Icon(Icons.verified_user),
                  label: const Text('Request NAFDAC Approval'),
                ),
              ],
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController ctrl,
    String label,
    String hint, {
    TextInputType keyboardType = TextInputType.text,
    String? Function(String?)? validator,
  }) =>
      TextFormField(
        controller: ctrl,
        keyboardType: keyboardType,
        decoration:
            InputDecoration(labelText: label, hintText: hint),
        validator: validator ??
            (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
      );

  @override
  void dispose() {
    _drugNameCtrl.dispose();
    _nafdacCtrl.dispose();
    _batchCtrl.dispose();
    _quantityCtrl.dispose();
    super.dispose();
  }
}
