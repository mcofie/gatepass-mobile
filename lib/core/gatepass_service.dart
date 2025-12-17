import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:gatepass_check_in/core/models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

class GatePassService {
  static final SupabaseClient _client = Supabase.instance.client;
  static const String _storageKey = 'gatepass_session';

  static const String _storageKeyCachedGuests = 'gatepass_cached_guests';
  static const String _storageKeyOfflineQueue = 'gatepass_offline_queue';
  
  // Settings Keys
  static const String _keySound = 'gatepass_sound_enabled';
  static const String _keyHaptics = 'gatepass_haptics_enabled';

  // State
  static bool soundEnabled = true;
  static bool hapticsEnabled = true;
  static List<Map<String, dynamic>> recentScans = []; // In-memory history

  // Current Session
  static EventStaff? currentStaff;

  // Login
  // Returns null on success, error message string on failure
  static Future<String?> login(String accessCode) async {
    try {
      final response = await _client
          .from('event_staff')
          .select('*, events(title)')
          .eq('access_code', accessCode)
          .maybeSingle();

      if (response != null) {
        currentStaff = EventStaff.fromJson(response);
        await _saveSession(currentStaff!); // Persist session
        return null; // Success
      }
      return 'Access Code not found';
    } catch (e) {
      debugPrint('Login Error: $e');
      return 'Error: ${e.toString()}';
    }
  }

  // Session Persistence
  static Future<void> _saveSession(EventStaff staff) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(staff.toJson()));
  }

  static Future<bool> restoreSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? data = prefs.getString(_storageKey);
      if (data != null) {
        final Map<String, dynamic> json = jsonDecode(data);
        currentStaff = EventStaff.fromJson(json);
        
        // Load Settings
        soundEnabled = prefs.getBool(_keySound) ?? true;
        hapticsEnabled = prefs.getBool(_keyHaptics) ?? true;
        
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Restore Session Error: $e');
      return false;
    }
  }
  
  static Future<void> toggleSound(bool value) async {
    soundEnabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keySound, value);
  }

  static Future<void> toggleHaptics(bool value) async {
    hapticsEnabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyHaptics, value);
  }

  static Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
    await prefs.remove(
      _storageKeyCachedGuests,
    ); // Optional: Clear cache on logout? Maybe keep for robustness.
    currentStaff = null;
  }

  // Fetch Guests (Tickets) - Online First, then Cache
  static Future<List<Guest>> fetchGuests() async {
    if (currentStaff == null) return [];

    try {
      // Join tickets with reservations, profiles, and ticket_tiers
      final response = await _client
          .from('tickets')
          .select('''
            id,
            qr_code_hash,
            status,
            checked_in_by,
            reservations (
              guest_name,
              guest_email
            ),
            profiles (
              full_name,
              email
            ),
            ticket_tiers (
              name
            )
          ''')
          .eq('event_id', currentStaff!.eventId);

      final List<dynamic> data = response as List<dynamic>;
      final guests = data.map((json) => Guest.fromTicketJson(json)).toList();

      // Cache guests
      await _cacheGuests(data);

      return guests;
    } catch (e) {
      debugPrint('Fetch Guests Error (Online): $e');
      // If offline or error, try cache
      return await _loadCachedGuests();
    }
  }

  static Future<void> _cacheGuests(List<dynamic> data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKeyCachedGuests, jsonEncode(data));
  }

  static Future<List<Guest>> _loadCachedGuests() async {
    final prefs = await SharedPreferences.getInstance();
    final String? data = prefs.getString(_storageKeyCachedGuests);
    if (data != null) {
      final List<dynamic> jsonList = jsonDecode(data);
      return jsonList.map((json) => Guest.fromTicketJson(json)).toList();
    }
    return [];
  }

  // Realtime Stream
  static Stream<List<Map<String, dynamic>>> streamTickets() {
    if (currentStaff == null) return const Stream.empty();

    return _client
        .from('tickets')
        .stream(primaryKey: ['id'])
        .eq('event_id', currentStaff!.eventId);
  }

  // Validate & Check-in Ticket (Online + Offline)
  // isCheckIn: true = Check IN, false = Check OUT
  static Future<Map<String, dynamic>> checkInTicket(
    String rawCode, {
    bool isCheckIn = true,
  }) async {
    if (currentStaff == null) {
      return {'success': false, 'message': 'Not authenticated'};
    }

    final String scannedCode = rawCode.trim();

    try {
      return await _checkInOnline(scannedCode, isCheckIn: isCheckIn);
    } catch (e) {
      debugPrint('Online Check-in Failed: $e');
      // Offline Mode (Only supports Check-IN for now, hard to do Check-OUT offline without complicated sync)
      if (!isCheckIn) {
        return {
          'success': false,
          'message': 'Offline: Check-out not available',
        };
      }
      return await _checkInOffline(scannedCode);
    }
  }

  static Future<Map<String, dynamic>> _checkInOnline(
    String scannedCode, {
    required bool isCheckIn,
  }) async {
    final isUuid = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
      caseSensitive: false,
    ).hasMatch(scannedCode);

    Map<String, dynamic>? ticketResponse;

    if (isUuid) {
      ticketResponse = await _client
          .from('tickets')
          .select(
            '*, reservations(guest_name), profiles(full_name), ticket_tiers(name)',
          )
          .eq('event_id', currentStaff!.eventId)
          .or('id.eq.$scannedCode,qr_code_hash.eq.$scannedCode')
          .maybeSingle();
    } else {
      ticketResponse = await _client
          .from('tickets')
          .select(
            '*, reservations(guest_name), profiles(full_name), ticket_tiers(name)',
          )
          .eq('event_id', currentStaff!.eventId)
          .eq('qr_code_hash', scannedCode)
          .maybeSingle();
    }

    if (ticketResponse == null) {
      return {'success': false, 'message': 'Invalid Ticket'};
    }

    final ticketId = ticketResponse['id'];
    final status = ticketResponse['status'];
    final checkedInBy = ticketResponse['checked_in_by'];

    if (isCheckIn) {
      // CHECK-IN MODE
      if (status == 'checked_in' || checkedInBy != null) {
        return {
          'success': false,
          'message': 'Already Checked In',
          'ticket': ticketResponse,
        };
      }

      await _client
          .from('tickets')
          .update({'status': 'checked_in', 'checked_in_by': currentStaff!.id})
          .eq('id', ticketId);
    } else {
      // CHECK-OUT MODE (Re-entry allowed? For now effectively resets ticket to 'valid' or 'checked_out')
      // Let's set to 'checked_out' or simply null out checked_in_by if we want to allow immediate re-entry.
      // Or specific status 'checked_out'.
      // For simplicity: If we want to allow them to come back IN, we should probably set status back to 'valid'
      // OR have a specific 'checked_out' state.

      // Logic: Checkout clears the check-in flag so they can scan IN again.
      if (status != 'checked_in' && checkedInBy == null) {
        return {
          'success': false,
          'message': 'Not Checked In',
          'ticket': ticketResponse,
        };
      }

      await _client
          .from('tickets')
          .update({
            'status': 'valid', // Set back to valid for Re-entry
            'checked_in_by': null,
          })
          .eq('id', ticketId);
    }

    final result = _buildSuccessResponse(ticketResponse, isCheckIn: isCheckIn);
    _addToHistory(result);
    return result;
  }
  
  static void _addToHistory(Map<String, dynamic> result) {
    if (result['guest_name'] == null) return;
    
    final entry = {
      'guest_name': result['guest_name'],
      'time': DateTime.now(),
      'status': result['success'] ? (result['message'].contains('Check-in') ? 'Checked In' : 'Checked Out') : 'Error',
      'tier': result['ticket_tier'] ?? 'Unknown',
      'success': result['success'],
      'message': result['message']
    };
    
    // Add to top, keep max 50
    recentScans.insert(0, entry);
    if (recentScans.length > 50) {
      recentScans.removeLast();
    }
  }

  static Future<Map<String, dynamic>> _checkInOffline(
    String scannedCode,
  ) async {
    // ... (Existing offline logic, only handles Check-In) ...
    final prefs = await SharedPreferences.getInstance();
    final String? cachedData = prefs.getString(_storageKeyCachedGuests);

    if (cachedData == null) {
      return {'success': false, 'message': 'Offline: No Data'};
    }

    final List<dynamic> guestsJson = jsonDecode(cachedData);
    debugPrint(
      'Switching to Offline Check-in. Searching ${guestsJson.length} cached guests for code: "$scannedCode"',
    );

    Map<String, dynamic>? foundTicket;

    for (var ticket in guestsJson) {
      final ticketId = ticket['id']?.toString();
      final ticketHash = ticket['qr_code_hash']?.toString();

      if (ticketId == scannedCode || ticketHash == scannedCode) {
        foundTicket = ticket;
        debugPrint('Offline Match Found! ID: ${ticket['id']}');
        break;
      }
    }

    if (foundTicket == null) {
      debugPrint('Offline: No matching ticket found in cache.');
      return {'success': false, 'message': 'Offline: Invalid'};
    }

    if (foundTicket['status'] == 'checked_in' ||
        foundTicket['checked_in_by'] != null) {
      return {
        'success': false,
        'message': 'Offline: Already Used',
        'ticket': foundTicket,
      };
    }

    await _addToOfflineQueue(foundTicket['id']);

    // Optimistic Update
    foundTicket['status'] = 'checked_in';
    foundTicket['checked_in_by'] = currentStaff!.id;

    final index = guestsJson.indexWhere((t) => t['id'] == foundTicket!['id']);
    if (index != -1) {
      guestsJson[index] = foundTicket;
      await prefs.setString(_storageKeyCachedGuests, jsonEncode(guestsJson));
    }

    return _buildSuccessResponse(foundTicket, isCheckIn: true);
  }

  // ... (Queue sync remains code) ...

  static Future<void> _addToOfflineQueue(String ticketId) async {
    final prefs = await SharedPreferences.getInstance();
    List<String> queue = prefs.getStringList(_storageKeyOfflineQueue) ?? [];
    if (!queue.contains(ticketId)) {
      queue.add(ticketId);
      await prefs.setStringList(_storageKeyOfflineQueue, queue);
    }
  }

  static Future<void> syncOfflineQueue() async {
    final prefs = await SharedPreferences.getInstance();
    List<String> queue = prefs.getStringList(_storageKeyOfflineQueue) ?? [];
    if (queue.isEmpty) return;

    List<String> syncedIds = [];

    for (String ticketId in queue) {
      try {
        await _client
            .from('tickets')
            .update({'status': 'checked_in', 'checked_in_by': currentStaff!.id})
            .eq('id', ticketId);
        syncedIds.add(ticketId);
      } catch (e) {
        debugPrint('Sync Failed for $ticketId: $e');
        break;
      }
    }

    queue.removeWhere((id) => syncedIds.contains(id));
    await prefs.setStringList(_storageKeyOfflineQueue, queue);
  }

  static Map<String, dynamic> _buildSuccessResponse(
    Map<String, dynamic> ticketData, {
    bool isCheckIn = true,
  }) {
    String guestName = 'Unknown Guest';
    String tierName = 'General';

    if (ticketData['reservations'] != null) {
      final res = ticketData['reservations'];
      if (res['guest_name'] != null) guestName = res['guest_name'];
    }
    if (guestName == 'Unknown Guest' && ticketData['profiles'] != null) {
      final prof = ticketData['profiles'];
      if (prof['full_name'] != null) guestName = prof['full_name'];
    }

    if (ticketData['ticket_tiers'] != null) {
      tierName = ticketData['ticket_tiers']['name'] ?? 'General';
    }

    return {
      'success': true,
      'message': isCheckIn ? 'Check-in Successful' : 'Check-out Successful',
      'guest_name': guestName,
      'ticket_tier': tierName,
    };
  }
}
