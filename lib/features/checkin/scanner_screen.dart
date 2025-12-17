import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:gatepass_check_in/features/settings/settings_screen.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:gatepass_check_in/core/feedback_service.dart';
import 'package:gatepass_check_in/core/gatepass_service.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'dart:async';

import 'package:flutter/services.dart';

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key});

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late MobileScannerController controller;
  late AnimationController _scanLineController;
  late Animation<double> _scanLineAnimation;
  bool _isProcessing = false;
  bool _isCheckInMode = true; // Added missing state variable
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  @override
  void initState() {
    super.initState();
    controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      returnImage: false,
    );

    // Scan Line Animation
    _scanLineController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _scanLineAnimation = Tween<double>(begin: 0.1, end: 0.9).animate(
      CurvedAnimation(parent: _scanLineController, curve: Curves.easeInOut),
    );

    WidgetsBinding.instance.addObserver(this);

    // Auto-Sync Listener
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen((
      results,
    ) {
      final isOnline = !results.contains(ConnectivityResult.none);
      if (isOnline) {
        debugPrint('Online detected: Syncing offline queue...');
        GatePassService.syncOfflineQueue();
      }
    });

    _startScanner();
  }

  void _startScanner() {
    try {
      controller.start();
    } catch (e) {
      debugPrint('Error starting scanner: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!controller.value.isInitialized) return;
    switch (state) {
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        break;
      case AppLifecycleState.paused:
        controller.stop();
        break;
      case AppLifecycleState.resumed:
        _startScanner();
        break;
      case AppLifecycleState.inactive:
        controller.stop();
        break;
    }
  }

  Future<void> _handleScan(Barcode barcode) async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);

    final String? code = barcode.rawValue?.trim();
    debugPrint('Barcode found! $code');

    if (code != null) {
      final result = await GatePassService.checkInTicket(
        code,
        isCheckIn: _isCheckInMode,
      );

      if (!mounted) return;

      if (result['success']) {
        await HapticFeedback.heavyImpact(); // PRO FEATURE: HAPTICS
        await FeedbackService.playSuccess();
        _showResultModal(
          success: true,
          title: _isCheckInMode ? 'Verified' : 'Checked Out',
          message: result['message'],
          guestName: result['guest_name'],
          ticketTier: result['ticket_tier'],
        );
      } else {
        await HapticFeedback.vibrate(); // Error Buzz
        await FeedbackService.playError();
        // Check if it's "Already Checked In" or "Not Checked In"
        String msg = result['message'];
        bool isDuplicate = msg == 'Already Checked In';
        bool isNotCheckedIn = msg == 'Not Checked In';

        _showResultModal(
          success: false,
          title: isDuplicate
              ? 'Already Scanned'
              : (isNotCheckedIn ? 'Not Scanned In' : 'Error'),
          message: msg,
          guestName: isDuplicate ? 'Already Verified' : null,
          isDuplicate: isDuplicate,
        );
      }
    }

    await Future.delayed(const Duration(seconds: 2));
    if (mounted) {
      setState(() => _isProcessing = false);
    }
  }

  double _zoomFactor = 0.0;

  // ... (existing initState etc)

  Future<void> _handleManualEntry() async {
    final TextEditingController textController = TextEditingController();
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1C1C1E),
        title: const Text(
          'Enter Ticket Code',
          style: TextStyle(color: Colors.white),
        ),
        content: TextField(
          controller: textController,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: 'e.g. TICKET-123',
            hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.3)),
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.05),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Colors.white54),
            ),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              if (textController.text.isNotEmpty) {
                // Simulate a barcode scan with the manual text
                _handleScan(Barcode(rawValue: textController.text.trim()));
              }
            },
            child: const Text(
              'Check In',
              style: TextStyle(color: Colors.blueAccent),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final double cutOutSize = 280;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Camera Feed
          MobileScanner(
            controller: controller,
            onDetect: (capture) {
              if (_isProcessing) return;
              for (final barcode in capture.barcodes) {
                _handleScan(barcode);
                break;
              }
            },
          ),

          // 2. Blurred Overlay with Hole
          ClipPath(
            clipper: InvertedRectClipper(cutOutSize: cutOutSize),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: Container(
                color: Colors.black.withValues(alpha: 0.6), // Slightly darker
              ),
            ),
          ),

          // 3. Scan Line Animation & Border
          Center(
            child: SizedBox(
              width: cutOutSize,
              height: cutOutSize,
              child: Stack(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.3),
                        width: 1,
                      ),
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                  // Animated Line
                  AnimatedBuilder(
                    animation: _scanLineAnimation,
                    builder: (context, child) {
                      return Positioned(
                        top: cutOutSize * _scanLineAnimation.value,
                        left: 0,
                        right: 0,
                        child: Container(
                          height: 2,
                          decoration: BoxDecoration(
                            color: Colors.redAccent,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.redAccent.withValues(alpha: 0.5),
                                blurRadius: 4,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),

          // 4. UI Elements
          SafeArea(
            child: Stack(
              children: [
                // Offline Banner removed (Handled globally in MainScreen)
                Column(
                  children: [
                    // Top Bar
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 20,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          // Left: Settings
                          _buildGlassIcon(
                            icon: Icons.settings,
                            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
                          ),
                          
                          // Center: Brand / History Combo
                          Row(
                            children: [
                                _buildGlassIcon(
                                  icon: Icons.history,
                                  onTap: _showHistoryModal,
                                ),
                            ],
                          ),

                          // Right: Flash
                          ValueListenableBuilder(
                            valueListenable: controller,
                            builder: (context, state, child) {
                              final bool isFlashOn = state.torchState == TorchState.on;
                              return _buildGlassIcon(
                                icon: isFlashOn ? Icons.flash_on : Icons.flash_off,
                                isActive: isFlashOn,
                                onTap: () => controller.toggleTorch(),
                              );
                            },
                          ),
                        ],
                      ),
                    ),

                    // MODE TOGGLE (PRO FEATURE)
                    Center(
                      child: Container(
                        margin: const EdgeInsets.only(top: 10),
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(30),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildModeButton(
                              title: 'Check In',
                              isSelected: _isCheckInMode,
                              onTap: () =>
                                  setState(() => _isCheckInMode = true),
                            ),
                            _buildModeButton(
                              title: 'Check Out',
                              isSelected: !_isCheckInMode,
                              onTap: () =>
                                  setState(() => _isCheckInMode = false),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const Spacer(),

                    // Zoom Slider
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 40),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.remove,
                            color: Colors.white54,
                            size: 20,
                          ),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                activeTrackColor: Colors.white,
                                inactiveTrackColor: Colors.white24,
                                thumbColor: Colors.white,
                                overlayColor: Colors.white.withValues(
                                  alpha: 0.2,
                                ),
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 8,
                                ),
                              ),
                              child: Slider(
                                value: _zoomFactor,
                                min: 0.0,
                                max: 1.0,
                                onChanged: (value) {
                                  setState(() => _zoomFactor = value);
                                  controller.setZoomScale(value);
                                },
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.add,
                            color: Colors.white54,
                            size: 20,
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Manual Entry Button
                    TextButton.icon(
                      onPressed: _handleManualEntry,
                      style: TextButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.1),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(30),
                        ),
                      ),
                      icon: const Icon(Icons.keyboard, color: Colors.white),
                      label: const Text(
                        'Enter Code Manually',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),

                    const SizedBox(height: 10),

                    // Instructions
                    const Text(
                      'Align ticket QR code within frame',
                      style: TextStyle(color: Colors.white54, fontSize: 13),
                    ),

                    const SizedBox(height: 30),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeButton({
    required String title,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Text(
          title,
          style: TextStyle(
            color: isSelected ? Colors.black : Colors.white70,
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
      ),
    );
  }

  Widget _buildGlassIcon({
    required IconData icon,
    required VoidCallback onTap,
    bool isActive = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: isActive
                  ? Colors.white
                  : Colors.black.withValues(alpha: 0.3),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: Icon(
              icon,
              color: isActive ? Colors.black : Colors.white,
              size: 24,
            ),
          ),
        ),
      ),
    );
  }

  void _showResultModal({
    required bool success,
    required String title,
    required String message,
    String? guestName,
    String? ticketTier,
    bool isDuplicate = false,
  }) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: const Color(
                0xFF1C1C1E,
              ).withValues(alpha: 0.8), // Semi-transparent
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              border: Border(
                top: BorderSide(
                  color: success
                      ? Colors.green
                      : (isDuplicate ? Colors.orange : Colors.red),
                  width: 4,
                ),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // ... (Modal Content - same as before, just kept inside for context if needed, but I'll paste the full content)
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: success
                        ? Colors.green.withValues(alpha: 0.2)
                        : (isDuplicate
                              ? Colors.orange.withValues(alpha: 0.2)
                              : Colors.red.withValues(alpha: 0.2)),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    success
                        ? Icons.check
                        : (isDuplicate
                              ? Icons.warning_amber_rounded
                              : Icons.close),
                    color: success
                        ? Colors.green
                        : (isDuplicate ? Colors.orange : Colors.red),
                    size: 32,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (guestName != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    guestName,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 18),
                  ),
                ],
                if (ticketTier != null) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      ticketTier,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      'Scan Next',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showHistoryModal() {
    // Refresh local list state when opening
    final history = GatePassService.recentScans;
    
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        builder: (_, scrollController) => ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              color: const Color(0xFF1C1C1E).withValues(alpha: 0.95),
              child: Column(
                children: [
                   // Handle
                   Center(
                     child: Container(
                       margin: const EdgeInsets.only(top: 12, bottom: 12),
                       width: 40,
                       height: 4,
                       decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                     ),
                   ),
                   const Text('Recent Activity', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                   const SizedBox(height: 16),
                   
                   Expanded(
                     child: history.isEmpty 
                     ? Center(child: Text('No scans yet', style: TextStyle(color: Colors.white.withValues(alpha: 0.5))))
                     : ListView.separated(
                       controller: scrollController,
                       padding: const EdgeInsets.all(16),
                       itemCount: history.length,
                       separatorBuilder: (_, __) => const Divider(color: Colors.white10),
                       itemBuilder: (context, index) {
                         final item = history[index];
                         final bool isSuccess = item['success'] == true;
                         final dt = item['time'] as DateTime;
                         
                         return ListTile(
                           leading: Container(
                             padding: const EdgeInsets.all(8),
                             decoration: BoxDecoration(
                               color: isSuccess ? Colors.green.withValues(alpha: 0.2) : Colors.red.withValues(alpha: 0.2),
                               shape: BoxShape.circle,
                             ),
                             child: Icon(isSuccess ? Icons.check : Icons.close, color: isSuccess ? Colors.green : Colors.red, size: 16),
                           ),
                           title: Text(item['guest_name'], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                           subtitle: Text('${item['message']} • ${item['tier']}', style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12)),
                           trailing: Text(
                             '${dt.hour}:${dt.minute.toString().padLeft(2, '0')}', 
                             style: TextStyle(color: Colors.white.withValues(alpha: 0.4), fontSize: 12)
                           ),
                         );
                       },
                     ),
                   ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Future<void> dispose() async {
    _connectivitySubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _scanLineController.dispose();
    await controller.dispose();
    super.dispose();
  }
}

class InvertedRectClipper extends CustomClipper<Path> {
  final double cutOutSize;

  InvertedRectClipper({this.cutOutSize = 280});

  @override
  Path getClip(Size size) {
    return Path()
      ..addPath(
        Path()..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(size.width / 2, size.height / 2),
              width: cutOutSize,
              height: cutOutSize,
            ),
            const Radius.circular(24),
          ),
        ),
        Offset.zero,
      )
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..fillType = PathFillType.evenOdd;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}
