import 'package:flutter/material.dart';
import 'package:gatepass_check_in/features/checkin/guest_list_screen.dart';
import 'package:gatepass_check_in/features/checkin/scanner_screen.dart';
import 'package:gatepass_check_in/features/dashboard/stats_screen.dart';
import 'dart:async'; // For StreamSubscription
import 'package:gatepass_check_in/core/gatepass_service.dart'; // For syncOfflineQueue
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_animate/flutter_animate.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex = 0;
  
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  bool _isOffline = false;

  @override
  void initState() {
    super.initState();
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen((
      results,
    ) {
      final isOffline = results.contains(ConnectivityResult.none);
      setState(() => _isOffline = isOffline);

      if (!isOffline) {
        debugPrint('Global: Online detected, syncing...');
        GatePassService.syncOfflineQueue();
      }
    });
  }

  @override
  void dispose() {
    _connectivitySubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          // 1. Content
          // Scanner: Keep alive to avoid camera lag (Offstage)
          Offstage(
            offstage: _currentIndex != 0,
            child: const ScannerScreen(),
          ),
          
          // Guest List: Keep alive to preserve scroll/search (Offstage)
          Offstage(
             offstage: _currentIndex != 1,
             child: const GuestListScreen(),
          ),

          // Dashboard: Rebuild on visit to ensure fresh data
          if (_currentIndex == 2)
            const StatsScreen(),

          // 2. Global Offline Banner
          if (_isOffline)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Container(
                  height: 32,
                  color: Colors.amber,
                  alignment: Alignment.center,
                  child: const Text(
                    'OFFLINE MODE',
                    style: TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      letterSpacing: 1.2,
                    ),
                  ),
                ).animate().fadeIn(duration: 300.ms),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            60,
            0,
            60,
            30,
          ), // More horizontal padding for tighter grouping
          child: Container(
            height: 64, // Slightly taller for icons
            decoration: BoxDecoration(
              color: const Color(
                0xFF1C1C1E,
              ).withValues(alpha: 0.9), // Darker, slightly transparent
              borderRadius: BorderRadius.circular(32),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.1),
                width: 0.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.4),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _buildNavIcon(Icons.qr_code_scanner_rounded, 0),
                _buildNavIcon(Icons.list_alt_rounded, 1),
                _buildNavIcon(Icons.analytics_rounded, 2),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavIcon(IconData icon, int index) {
    final isSelected = _currentIndex == index;
    return GestureDetector(
      onTap: () => setState(() => _currentIndex = index),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 50,
        height: 50,
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          shape: BoxShape.circle,
        ),
        child: Icon(
          icon,
          color: isSelected ? Colors.black : Colors.white54,
          size: 26,
        ),
      ),
    );
  }
}
