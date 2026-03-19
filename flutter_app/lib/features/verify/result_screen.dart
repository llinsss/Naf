import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/blockchain_service.dart';
import '../../core/router.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/utils/strings.dart';

class ResultScreen extends StatefulWidget {
  final BigInt tokenId;
  const ResultScreen({super.key, required this.tokenId});

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  late Future<VerifyResult> _future;
  String _lang = 'en';

  @override
  void initState() {
    super.initState();
    _future = blockchainService.verify(widget.tokenId);
  }

  void _reportToNafdac() => launchUrl(
    Uri.parse(
        'https://wa.me/2348001623322?text=Suspicious+medicine+tokenId:+${widget.tokenId}'),
    mode: LaunchMode.externalApplication,
  );

  void _share(bool genuine) => Share.share(
    'I verified a medicine on NafChain: '
    '${genuine ? "✅ GENUINE" : "❌ FAKE/SUSPICIOUS"}\n'
    'Token: ${widget.tokenId}\n'
    'Verify: https://nafchain.app/verify/${widget.tokenId}',
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: FutureBuilder<VerifyResult>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const _LoadingView();
          }
          if (snap.hasError) {
            return _ErrorView(onRetry: () => setState(() {
              _future = blockchainService.verify(widget.tokenId);
            }));
          }
          final result = snap.data!;
          return result.isGenuine
              ? _GenuineView(
                  result: result,
                  lang: _lang,
                  onShare: () => _share(true),
                  onLangChange: (l) => setState(() => _lang = l),
                )
              : _FakeView(
                  result: result,
                  lang: _lang,
                  onReport: _reportToNafdac,
                  onShare: () => _share(false),
                  onLangChange: (l) => setState(() => _lang = l),
                );
        },
      ),
    );
  }
}

// ─── Loading ──────────────────────────────────────────────────────────────────
class _LoadingView extends StatelessWidget {
  const _LoadingView();

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: NafColors.green,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(
                  color: Colors.white, strokeWidth: 3),
              const SizedBox(height: 24),
              const Text('Verifying on blockchain...',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text('Checking Polygon network',
                  style: TextStyle(
                      color: Colors.white.withOpacity(0.7), fontSize: 14)),
            ],
          ),
        ),
      );
}

// ─── Error ────────────────────────────────────────────────────────────────────
class _ErrorView extends StatelessWidget {
  final VoidCallback onRetry;
  const _ErrorView({required this.onRetry});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off, size: 64, color: NafColors.textSecond),
              const SizedBox(height: 16),
              const Text('Could not connect',
                  style: TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text('Check your internet connection',
                  style: TextStyle(color: NafColors.textSecond)),
              const SizedBox(height: 24),
              ElevatedButton(
                  onPressed: onRetry, child: const Text('Retry')),
              TextButton(
                  onPressed: () => context.go('/scan'),
                  child: const Text('Scan Again')),
            ],
          ),
        ),
      );
}

// ─── Genuine ──────────────────────────────────────────────────────────────────
class _GenuineView extends StatelessWidget {
  final VerifyResult result;
  final String lang;
  final VoidCallback onShare;
  final ValueChanged<String> onLangChange;

  const _GenuineView({
    required this.result,
    required this.lang,
    required this.onShare,
    required this.onLangChange,
  });

  @override
  Widget build(BuildContext context) {
    final s = result.summary;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 280,
            pinned: true,
            backgroundColor: NafColors.green,
            leading: BackButton(onPressed: () => context.go('/scan')),
            actions: [_LangPicker(current: lang, onChange: onLangChange)],
            flexibleSpace: FlexibleSpaceBar(
              background: Container(
                color: NafColors.green,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(height: 60),
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: const BoxDecoration(
                          color: Colors.white, shape: BoxShape.circle),
                      child: const Icon(Icons.check_circle,
                          color: NafColors.green, size: 64),
                    )
                        .animate()
                        .scale(
                            duration: 600.ms, curve: Curves.elasticOut),
                    const SizedBox(height: 16),
                    Text(
                      AppStrings.get('genuine', lang),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 2,
                      ),
                    ).animate().fadeIn(delay: 300.ms),
                    if (result.fromCache)
                      Container(
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                            AppStrings.get('offline_notice', lang),
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12)),
                      ),
                  ],
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                _DrugInfoCard(summary: s),
                const SizedBox(height: 16),
                if (result.history.isNotEmpty)
                  _JourneyTimeline(history: result.history),
                const SizedBox(height: 16),
                _NafdacBadge(
                    approved: !s.isExpired && !s.isRecalled,
                    number: s.nafdacRegNumber),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: onShare,
                  icon: const Icon(Icons.share),
                  label: Text(AppStrings.get('share', lang)),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => context.go('/scan'),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: Text(AppStrings.get('scan_again', lang)),
                ),
                const SizedBox(height: 32),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Fake / Suspicious ────────────────────────────────────────────────────────
class _FakeView extends StatelessWidget {
  final VerifyResult result;
  final String lang;
  final VoidCallback onReport;
  final VoidCallback onShare;
  final ValueChanged<String> onLangChange;

  const _FakeView({
    required this.result,
    required this.lang,
    required this.onReport,
    required this.onShare,
    required this.onLangChange,
  });

  @override
  Widget build(BuildContext context) {
    final s = result.summary;
    final label = s.isRecalled
        ? AppStrings.get('recalled', lang)
        : s.isExpired
            ? AppStrings.get('expired', lang)
            : AppStrings.get('fake', lang);

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 280,
            pinned: true,
            backgroundColor: NafColors.error,
            leading: BackButton(onPressed: () => context.go('/scan')),
            actions: [_LangPicker(current: lang, onChange: onLangChange)],
            flexibleSpace: FlexibleSpaceBar(
              background: Container(
                color: NafColors.error,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(height: 60),
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: const BoxDecoration(
                          color: Colors.white, shape: BoxShape.circle),
                      child: const Icon(Icons.cancel,
                          color: NafColors.error, size: 64),
                    ).animate().shake(duration: 600.ms),
                    const SizedBox(height: 16),
                    Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.5,
                      ),
                    ).animate().fadeIn(delay: 200.ms),
                    const SizedBox(height: 8),
                    const Text('DO NOT USE THIS MEDICINE',
                        style: TextStyle(
                            color: Colors.white70, fontSize: 14)),
                  ],
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                if (s.exists) _DrugInfoCard(summary: s),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: NafColors.error.withOpacity(0.08),
                    border: Border.all(
                        color: NafColors.error.withOpacity(0.3)),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(Icons.warning_amber, color: NafColors.error),
                        SizedBox(width: 8),
                        Text('What to do:',
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16)),
                      ]),
                      SizedBox(height: 12),
                      _BulletPoint(
                          'Stop using this medicine immediately'),
                      _BulletPoint('Keep the pack as evidence'),
                      _BulletPoint(
                          'Report to NAFDAC using the button below'),
                      _BulletPoint(
                          'Return to the pharmacy where you bought it'),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: onReport,
                  style: ElevatedButton.styleFrom(
                      backgroundColor: NafColors.error),
                  icon: const Icon(Icons.report),
                  label: Text(AppStrings.get('report_nafdac', lang)),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: onShare,
                  icon: const Icon(Icons.share),
                  label: Text(AppStrings.get('share', lang)),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => context.go('/scan'),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: Text(AppStrings.get('scan_again', lang)),
                ),
                const SizedBox(height: 32),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Drug info card ───────────────────────────────────────────────────────────
class _DrugInfoCard extends StatelessWidget {
  final VerifySummary summary;
  const _DrugInfoCard({required this.summary});

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('dd MMM yyyy');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drug name comes from IPFS metadata; show batch as title fallback
            Text(
              summary.batchNumber.isNotEmpty
                  ? summary.batchNumber
                  : 'Unknown Drug',
              style: const TextStyle(
                  fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            _InfoRow('Batch',       summary.batchNumber),
            _InfoRow('NAFDAC No.',  summary.nafdacRegNumber),
            _InfoRow('Manufactured',
                fmt.format(summary.manufactureDate)),
            _InfoRow('Expires',     fmt.format(summary.expiryDate)),
            _InfoRow('Owner',
                '${summary.currentOwner.substring(0, 10)}…'),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  const _InfoRow(this.label, this.value);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(
              width: 120,
              child: Text(label,
                  style: const TextStyle(
                      color: NafColors.textSecond, fontSize: 13)),
            ),
            Expanded(
                child: Text(value,
                    style: const TextStyle(
                        fontWeight: FontWeight.w500))),
          ],
        ),
      );
}

// ─── Journey timeline ─────────────────────────────────────────────────────────
class _JourneyTimeline extends StatelessWidget {
  final List<TraceEvent> history;
  const _JourneyTimeline({required this.history});

  static const _icons = [
    Icons.factory,
    Icons.local_shipping,
    Icons.warehouse,
    Icons.local_pharmacy,
    Icons.shopping_bag,
    Icons.block,
  ];

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Supply Chain Journey',
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              ...history.asMap().entries.map((e) {
                final step   = e.value;
                final isLast = e.key == history.length - 1;
                final icon   = _icons[e.key.clamp(0, _icons.length - 1)];
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: NafColors.green.withOpacity(0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(icon,
                            color: NafColors.green, size: 18),
                      ),
                      if (!isLast)
                        Container(
                            width: 2,
                            height: 44,
                            color: NafColors.green.withOpacity(0.2)),
                    ]),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(step.location,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                            if (step.notes.isNotEmpty)
                              Text(step.notes,
                                  style: const TextStyle(
                                      color: NafColors.textSecond,
                                      fontSize: 13)),
                            Text(
                              DateFormat('dd MMM yyyy, HH:mm')
                                  .format(step.timestamp),
                              style: const TextStyle(
                                  color: NafColors.textSecond,
                                  fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              }),
            ],
          ),
        ),
      );
}

// ─── NAFDAC badge ─────────────────────────────────────────────────────────────
class _NafdacBadge extends StatelessWidget {
  final bool approved;
  final String number;
  const _NafdacBadge({required this.approved, required this.number});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: approved
              ? NafColors.green.withOpacity(0.08)
              : NafColors.warning.withOpacity(0.08),
          border: Border.all(
              color: approved
                  ? NafColors.green.withOpacity(0.3)
                  : NafColors.warning.withOpacity(0.3)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(approved ? Icons.verified : Icons.pending,
                color: approved ? NafColors.green : NafColors.warning),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  approved
                      ? 'NAFDAC Approved'
                      : 'Pending NAFDAC Approval',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: approved
                        ? NafColors.green
                        : NafColors.warning,
                  ),
                ),
                Text('Reg. No: $number',
                    style: const TextStyle(
                        color: NafColors.textSecond, fontSize: 13)),
              ],
            ),
          ],
        ),
      );
}

class _BulletPoint extends StatelessWidget {
  final String text;
  const _BulletPoint(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('• ',
                style: TextStyle(
                    color: NafColors.error,
                    fontWeight: FontWeight.bold)),
            Expanded(
                child: Text(text,
                    style: const TextStyle(fontSize: 14))),
          ],
        ),
      );
}

class _LangPicker extends StatelessWidget {
  final String current;
  final ValueChanged<String> onChange;
  const _LangPicker({required this.current, required this.onChange});

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        icon: const Icon(Icons.language, color: Colors.white),
        onSelected: onChange,
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'en',  child: Text('English')),
          PopupMenuItem(value: 'yo',  child: Text('Yoruba')),
          PopupMenuItem(value: 'ha',  child: Text('Hausa')),
          PopupMenuItem(value: 'pcm', child: Text('Pidgin')),
        ],
      );
}
