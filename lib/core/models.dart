class EventStaff {
  final String id;
  final String eventId;
  final String name;
  final String role;
  final String eventName;

  EventStaff({
    required this.id,
    required this.eventId,
    required this.name,
    required this.role,
    this.eventName = 'Unknown Event',
  });

  factory EventStaff.fromJson(Map<String, dynamic> json) {
    String evtName = 'Unknown Event';
    if (json['events'] != null) {
      if (json['events']['name'] != null) {
        evtName = json['events']['name'];
      } else if (json['events']['title'] != null) {
        evtName = json['events']['title'];
      }
    }

    return EventStaff(
      id: json['id'],
      eventId: json['event_id'],
      name: json['name'],
      role: json['role'] ?? 'staff',
      eventName:
          json['event_name'] ??
          evtName, // Check flat (from prefs) or nested (from DB)
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'event_id': eventId,
      'name': name,
      'role': role,
      'event_name': eventName,
    };
  }
}

class Guest {
  final String ticketId;
  final String name;
  final String email;
  final bool checkedIn;
  final String status;
  final String ticketTier;

  Guest({
    required this.ticketId,
    required this.name,
    required this.email,
    required this.checkedIn,
    required this.status,
    required this.ticketTier,
  });

  factory Guest.fromTicketJson(Map<String, dynamic> json) {
    // Determine name/email from reservation or profile
    String name = 'Unknown Guest';
    String email = 'No Email';

    // Check reservation (guests)
    if (json['reservations'] != null) {
      final res = json['reservations'];
      if (res['guest_name'] != null && res['guest_name'].isNotEmpty) {
        name = res['guest_name'];
      }
      if (res['guest_email'] != null && res['guest_email'].isNotEmpty) {
        email = res['guest_email'];
      }
    }

    // Fallback to profile (registered users) if reservation guest info is empty
    // (Or if the logic is: Profile takes precedence? Usually Guest Name > Profile Name for specific tickets)
    // Let's assume if name is still Unknown, try profile
    if (name == 'Unknown Guest' && json['profiles'] != null) {
      final prof = json['profiles'];
      if (prof['full_name'] != null) name = prof['full_name'];
      if (prof['email'] != null) email = prof['email'];
      // Note: email might be in profile or just auth table, but schema has email in profiles
    }

    // Safety for ticket tier
    String tier = 'General';
    if (json['ticket_tiers'] != null) {
      tier = json['ticket_tiers']['name'] ?? 'General';
    }

    // Check status
    // status 'valid' usually means not checked in yet if 'used'/'checked_in' implies checked in.
    // Or we look at checked_in_by
    final status = json['status'] ?? 'valid';
    final checkedInBy = json['checked_in_by'];
    final bool isCheckedIn = (status == 'checked_in') || (checkedInBy != null);

    return Guest(
      ticketId: json['id'],
      name: name,
      email: email,
      checkedIn: isCheckedIn,
      status: status,
      ticketTier: tier,
    );
  }
}
