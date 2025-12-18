import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:gatepass_check_in/features/settings/settings_screen.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:gatepass_check_in/core/feedback_service.dart';
import 'package:gatepass_check_in/core/gatepass_service.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class ScannerScreen extends StatefulWidget {
  final bool isActive;
  const ScannerScreen({super.key, this.isActive = true});

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late MobileScannerController controller;
  late AnimationController _scanLineController;
  late Animation<double> _scanLineAnimation;
  final TextEditingController _manualInputController = TextEditingController();
  bool _isProcessing = false;
  bool _isCheckInMode = true;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  @override
  void initState() {
    super.initState();
    controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.normal,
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

    if (widget.isActive) {
      _startScanner();
    }
  }

  @override
  void didUpdateWidget(ScannerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _startScanner();
      _scanLineController.repeat(reverse: true);
    } else if (!widget.isActive && oldWidget.isActive) {
      controller.stop();
      _scanLineController.stop();
    }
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
        _scanLineController.stop();
        break;
      case AppLifecycleState.resumed:
        _startScanner();
        if (widget.isActive) _scanLineController.repeat(reverse: true);
        break;
      case AppLifecycleState.inactive:
        controller.stop();
        _scanLineController.stop();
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
        await _showResultModal(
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

        await _showResultModal(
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

    // Give a small cooldown before allowing the next scan to prevent accidental doubles
    await Future.delayed(const Duration(milliseconds: 500));
    
    if (mounted) {
      setState(() => _isProcessing = false);
    }
  }

  double _zoomFactor = 0.0;

  // ... (existing initState etc)

  void _handleManualEntry() {
    _manualInputController.clear();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1C1C1E),
        title: const Text(
          'Enter Ticket Code',
          style: TextStyle(color: Colors.white),
        ),
        content: TextField(
          controller: _manualInputController,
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
              if (_manualInputController.text.isNotEmpty) {
                // Simulate a barcode scan with the manual text
                _handleScan(Barcode(rawValue: _manualInputController.text.trim()));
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
    final double cutOutSize = 300;

    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final double screenWidth = constraints.maxWidth;
          final double screenHeight = constraints.maxHeight;
          final double verticalOffset = -0.1; // 45% of screen height
          final double centerY =
              (screenHeight / 2) + (screenHeight / 2 * verticalOffset);

          final Rect scanWindow = Rect.fromCenter(
            center: Offset(screenWidth / 2, centerY),
            width: cutOutSize,
            height: cutOutSize,
          );

          return Stack(
            fit: StackFit.expand,
            children: [
              // 1. Camera Feed
              MobileScanner(
                controller: controller,
                scanWindow: scanWindow,
                errorBuilder: (context, error, child) {
                  bool isPermissionError = error.errorCode == MobileScannerErrorCode.permissionDenied;
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(40.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isPermissionError ? Icons.lock_outline : Icons.videocam_off_outlined,
                            color: Colors.white54,
                            size: 48,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            isPermissionError ? "Camera Permission Denied" : "Cannot access camera",
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            isPermissionError 
                              ? "Please enable camera access in settings"
                              : "Please use the Manual Entry button below",
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white54),
                          ),
                          if (isPermissionError) ...[
                             const SizedBox(height: 24),
                             ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: Colors.black,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                              onPressed: () => openAppSettings(),
                              child: const Text("Open Settings"),
                             ),
                          ]
                        ],
                      ),
                    ),
                  );
                },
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
                clipper: InvertedRectClipper(
                  cutOutSize: cutOutSize,
                  verticalOffset: verticalOffset,
                ),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.7), // Darker overlay for focus
                  ),
                ),
              ),

              // 3. Scan Line Animation & Border
              Align(
                alignment: Alignment(0, verticalOffset),
                child: SizedBox(
                  width: cutOutSize,
                  height: cutOutSize,
                  child: Stack(
                    children: [
                      RepaintBoundary(
                        child: CustomPaint(
                          size: Size(cutOutSize, cutOutSize),
                          painter: ScannerBorderPainter(
                            color: Colors.white,
                            strokeWidth: 4,
                            radius: 24,
                            length: 40,
                          ),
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
                                    color:
                                        Colors.redAccent.withValues(alpha: 0.5),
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
                              _buildGlassIcon(
                                icon: Icons.settings,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const SettingsScreen(),
                                  ),
                                ),
                              ),
                              _buildGlassIcon(
                                icon: Icons.history,
                                onTap: _showHistoryModal,
                              ),
                              ValueListenableBuilder(
                                valueListenable: controller,
                                builder: (context, state, child) {
                                  final bool isFlashOn =
                                      state.torchState == TorchState.on;
                                  return _buildGlassIcon(
                                    icon: isFlashOn
                                        ? Icons.flash_on
                                        : Icons.flash_off,
                                    isActive: isFlashOn,
                                    onTap: () => controller.toggleTorch(),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),

                        // Mode Toggle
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
                                    overlayColor:
                                        Colors.white.withValues(alpha: 0.2),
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

                        // Manual Entry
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
          );
        },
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

  Future<void> _showResultModal({
    required bool success,
    required String title,
    required String message,
    String? guestName,
    String? ticketTier,
    bool isDuplicate = false,
  }) async {
    return await showModalBottomSheet(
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
    _manualInputController.dispose();
    await controller.dispose();
    super.dispose();
  }
}

class InvertedRectClipper extends CustomClipper<Path> {
  final double cutOutSize;
  final double verticalOffset;

  InvertedRectClipper({this.cutOutSize = 280, this.verticalOffset = -0.1});

  @override
  Path getClip(Size size) {
    // Convert Alignment(-0.2) to pixel offset
    final double pixelOffset = (size.height / 2) * verticalOffset;
    
    return Path()
      ..addPath(
        Path()..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(size.width / 2, (size.height / 2) + pixelOffset),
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

class ScannerBorderPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final double radius;
  final double length;

  ScannerBorderPainter({
    required this.color,
    this.strokeWidth = 3,
    this.radius = 24,
    this.length = 40,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final path = Path();
    // Top Left
    path.moveTo(0, length);
    path.lineTo(0, radius);
    path.quadraticBezierTo(0, 0, radius, 0);
    path.lineTo(length, 0);

    // Top Right
    path.moveTo(size.width - length, 0);
    path.lineTo(size.width - radius, 0);
    path.quadraticBezierTo(size.width, 0, size.width, radius);
    path.lineTo(size.width, length);

    // Bottom Right
    path.moveTo(size.width, size.height - length);
    path.lineTo(size.width, size.height - radius);
    path.quadraticBezierTo(
      size.width,
      size.height,
      size.width - radius,
      size.height,
    );
    path.lineTo(size.width - length, size.height);

    // Bottom Left
    path.moveTo(length, size.height);
    path.lineTo(radius, size.height);
    path.quadraticBezierTo(0, size.height, 0, size.height - radius);
    path.lineTo(0, size.height - length);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
