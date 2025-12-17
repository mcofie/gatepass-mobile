import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:gatepass_check_in/core/constants.dart';
import 'package:gatepass_check_in/core/theme.dart';
import 'package:gatepass_check_in/features/splash/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  debugPrint('GatePass: App Launching...');

  try {
    debugPrint('GatePass: Initializing Supabase...');
    await Supabase.initialize(
      url: AppConstants.supabaseUrl,
      anonKey: AppConstants.supabaseAnonKey,
      postgrestOptions: const PostgrestClientOptions(schema: 'gatepass'),
    );
    debugPrint('GatePass: Supabase Initialized.');
  } catch (e) {
    debugPrint('GatePass: Supabase init failed: $e');
  }

  runApp(const GatePassCheckInApp());
}

class GatePassCheckInApp extends StatelessWidget {
  const GatePassCheckInApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GatePass Check-in',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const SplashScreen(),
    );
  }
}
