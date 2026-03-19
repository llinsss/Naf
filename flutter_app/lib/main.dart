import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'shared/theme/app_theme.dart';
import 'core/router.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  runApp(const NafChainApp());
}

class NafChainApp extends StatelessWidget {
  const NafChainApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'NafChain',
    theme: nafTheme(),
    routerConfig: appRouter,
    debugShowCheckedModeBanner: false,
  );
}
