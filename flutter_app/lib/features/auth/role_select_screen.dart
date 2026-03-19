import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../shared/theme/app_theme.dart';

class RoleSelectScreen extends StatelessWidget {
  const RoleSelectScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 40),
              // Logo + title
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: NafColors.green,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: const Column(
                  children: [
                    Icon(Icons.verified_user, size: 64, color: Colors.white),
                    SizedBox(height: 12),
                    Text('NafChain',
                      style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Colors.white)),
                    Text('Pharmaceutical Verification',
                      style: TextStyle(fontSize: 14, color: Colors.white70)),
                  ],
                ),
              ),
              const SizedBox(height: 40),
              const Text('Who are you?',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text('Select your role to continue',
                style: TextStyle(color: NafColors.textSecond)),
              const SizedBox(height: 24),
              _RoleCard(
                icon: Icons.person,
                title: 'Consumer',
                subtitle: 'Verify your medicine is genuine',
                color: NafColors.green,
                onTap: () => context.go('/scan'),
              ),
              const SizedBox(height: 12),
              _RoleCard(
                icon: Icons.local_shipping,
                title: 'Supply Chain Actor',
                subtitle: 'Distributor / Wholesaler / Pharmacy',
                color: const Color(0xFF1565C0),
                onTap: () => context.go('/supply'),
              ),
              const SizedBox(height: 12),
              _RoleCard(
                icon: Icons.factory,
                title: 'Manufacturer',
                subtitle: 'Register batches & generate QR codes',
                color: const Color(0xFF6A1B9A),
                onTap: () => context.go('/mfr'),
              ),
              const SizedBox(height: 12),
              _RoleCard(
                icon: Icons.admin_panel_settings,
                title: 'NAFDAC / Admin',
                subtitle: 'Dashboard, approvals & recalls',
                color: const Color(0xFFC62828),
                onTap: () => context.go('/admin'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _RoleCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(16),
    child: Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: color.withOpacity(0.3)),
        borderRadius: BorderRadius.circular(16),
        color: color.withOpacity(0.05),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: Colors.white, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                Text(subtitle, style: const TextStyle(color: NafColors.textSecond, fontSize: 13)),
              ],
            ),
          ),
          Icon(Icons.arrow_forward_ios, size: 16, color: color),
        ],
      ),
    ),
  );
}
