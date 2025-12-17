import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:gatepass_check_in/core/theme.dart';
import 'package:gatepass_check_in/features/auth/login_screen.dart';
import 'package:gatepass_check_in/features/checkin/main_screen.dart';
import 'package:gatepass_check_in/core/gatepass_service.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    // After animation or delay, check session
    Future.delayed(const Duration(seconds: 2), () async {
      debugPrint('SplashScreen: Restoring Session...');
      bool hasSession = false;
      try {
        hasSession = await GatePassService.restoreSession().timeout(
          const Duration(seconds: 3),
          onTimeout: () {
            debugPrint('SplashScreen: Session restore timed out.');
            return false;
          },
        );
      } catch (e) {
        debugPrint('SplashScreen: Error restoring session: $e');
      }

      if (!mounted) return;

      debugPrint(
        'SplashScreen: Navigation to ${hasSession ? 'Main' : 'Login'}',
      );

      if (hasSession) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (context) => const MainScreen()),
        );
      } else {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (context) => const LoginScreen()),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.lightTheme.scaffoldBackgroundColor,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Placeholder for Logo
            Container(
                  width: 100,
                  height: 100,
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Icon(
                    Icons.confirmation_number_outlined,
                    color: Colors.white,
                    size: 50,
                  ),
                )
                .animate()
                .fade(duration: 600.ms)
                .scale(
                  delay: 200.ms,
                  duration: 400.ms,
                  curve: Curves.easeOutBack,
                ),

            const SizedBox(height: 24),

            Text(
                  'GatePass',
                  style: Theme.of(
                    context,
                  ).textTheme.displayLarge?.copyWith(color: Colors.black),
                )
                .animate()
                .fade(delay: 400.ms, duration: 600.ms)
                .slideY(
                  begin: 0.2,
                  end: 0,
                  duration: 600.ms,
                  curve: Curves.easeOut,
                ),
          ],
        ),
      ),
    );
  }
}
