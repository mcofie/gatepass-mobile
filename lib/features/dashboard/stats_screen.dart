import 'package:flutter/material.dart';
import 'package:gatepass_check_in/core/gatepass_service.dart';
import 'package:flutter_animate/flutter_animate.dart';

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  List<Map<String, dynamic>>? _lastKnownTickets;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              const Text(
                'Live Dashboard',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              if (GatePassService.currentStaff != null)
                Text(
                  GatePassService.currentStaff!.eventName,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.5)),
                ),

              const SizedBox(height: 32),

              // Realtime Stream of Tickets
              Expanded(
                child: StreamBuilder<List<Map<String, dynamic>>>(
                  stream: GatePassService.streamTickets(),
                  builder: (context, snapshot) {
                    // 1. Update Cache if Data Available
                    if (snapshot.hasData) {
                      _lastKnownTickets = snapshot.data;
                    }

                    // 2. Handle Error / No Data scenarios
                    if (snapshot.hasError) {
                      // Suppress error text, just log it
                      debugPrint('Stats Stream Error: ${snapshot.error}');

                      if (_lastKnownTickets != null) {
                        // Show stale data with warning
                        return _buildDashboardContent(
                          _lastKnownTickets!,
                          isOffline: true,
                        );
                      } else {
                        // No data at all + Error = Friendly Offline Message
                        return Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.wifi_off_rounded,
                                size: 48,
                                color: Colors.white.withValues(alpha: 0.3),
                              ),
                              const SizedBox(height: 16),
                              const Text(
                                'Sync Paused',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Connect to internet to view live stats.',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.5),
                                ),
                              ),
                            ],
                          ),
                        );
                      }
                    }

                    if (!snapshot.hasData && _lastKnownTickets == null) {
                      return const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      );
                    }

                    // 3. Normal State
                    return _buildDashboardContent(
                      _lastKnownTickets ?? [],
                      isOffline: false,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDashboardContent(
    List<Map<String, dynamic>> tickets, {
    required bool isOffline,
  }) {
    final totalTickets = tickets.length;
    final checkedIn = tickets
        .where((t) => t['status'] == 'checked_in' || t['checked_in_by'] != null)
        .length;
    final pending = totalTickets - checkedIn;

    return Column(
      children: [
        if (isOffline)
          Container(
            margin: const EdgeInsets.only(bottom: 24),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.orange.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.orange.withValues(alpha: 0.3)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.sync_disabled, size: 16, color: Colors.orange),
                const SizedBox(width: 8),
                const Text(
                  'Live updates paused',
                  style: TextStyle(color: Colors.orange, fontSize: 12),
                ),
              ],
            ),
          ).animate().fadeIn(),

        Expanded(
          child: SingleChildScrollView(
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _buildStatCard(
                        'Checked In',
                        '$checkedIn',
                        Colors.green,
                        showGraph: true,
                        progress: totalTickets > 0
                            ? checkedIn / totalTickets
                            : 0,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _buildStatCard(
                        'Pending',
                        '$pending',
                        Colors.orange,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _buildStatCard(
                  'Total Capacity',
                  '$totalTickets',
                  Colors.blueGrey,
                ),

                const SizedBox(height: 32),

                // Occupancy Bar
                const Text(
                  'Occupancy',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  height: 24,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.grey[900],
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: totalTickets > 0
                          ? (checkedIn / totalTickets).clamp(0.0, 1.0)
                          : 0,
                      child: Container(
                        color: _getOccupancyColor(checkedIn, totalTickets),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '${((totalTickets > 0 ? checkedIn / totalTickets : 0) * 100).toStringAsFixed(1)}%',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ],
    ).animate().fadeIn();
  }

  Color _getOccupancyColor(int current, int total) {
    if (total == 0) return Colors.green;
    final pct = current / total;
    if (pct > 0.9) return Colors.red;
    if (pct > 0.7) return Colors.orange;
    return Colors.green;
  }

  Widget _buildStatCard(
    String label,
    String value,
    Color color, {
    bool showGraph = false,
    double progress = 0,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E), // Dark card
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label.toUpperCase(),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.5),
                  fontSize: 11,
                  letterSpacing: 1,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Icon(
                Icons.analytics_outlined,
                color: color.withValues(alpha: 0.5),
                size: 16,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 32,
              fontWeight: FontWeight.bold,
              letterSpacing: -1,
            ),
          ),
          if (showGraph) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 4,
              child: LinearProgressIndicator(
                value: progress,
                backgroundColor: color.withValues(alpha: 0.2),
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
