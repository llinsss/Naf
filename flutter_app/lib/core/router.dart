import 'package:go_router/go_router.dart';
import '../features/verify/scan_screen.dart';
import '../features/verify/result_screen.dart';
import '../features/supply_chain/supply_scan_screen.dart';
import '../features/manufacturer/manufacturer_screen.dart';
import '../features/admin/admin_screen.dart';
import '../features/auth/role_select_screen.dart';
import 'blockchain_service.dart';

final blockchainService = BlockchainService();

final appRouter = GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(path: '/',         builder: (_, __) => const RoleSelectScreen()),
    GoRoute(path: '/scan',     builder: (_, __) => const ScanScreen()),
    GoRoute(
      path: '/result/:tokenId',
      builder: (_, state) {
        final tokenId = BigInt.parse(state.pathParameters['tokenId']!);
        return ResultScreen(tokenId: tokenId);
      },
    ),
    GoRoute(path: '/supply',   builder: (_, __) => const SupplyScanScreen()),
    GoRoute(path: '/mfr',      builder: (_, __) => const ManufacturerScreen()),
    GoRoute(path: '/admin',    builder: (_, __) => const AdminScreen()),
  ],
);
