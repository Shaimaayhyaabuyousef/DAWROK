import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/citizen_identity_service.dart';
import 'queue_ticket_screen.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
Color get citizenBlue => ac(Color(0xFF2196F3));
Color get citizenSoftBlue => bg(Color(0xFF64B9FA));
Color get citizenInk => fg(Color(0xFF192638));
BoxDecoration citizenPanel({Color? color, double radius = 18}) =>
    BoxDecoration(
      color: color ?? bg(Colors.white),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: bd(Color(0xFFE2F1FA))),
    );
String citizenTime(DateTime date) =>
    '${date.hour % 12 == 0 ? 12 : date.hour % 12}:${date.minute.toString().padLeft(2, '0')} ${date.hour < 12 ? 'AM' : 'PM'}';
Future<bool> openCitizenTicket(
  BuildContext context,
  String id,
  Map<String, dynamic> data,
) async {
  try {
    final nationalId = await CitizenIdentityService.instance.savedNationalId();
    if (!context.mounted) return false;
    final time = (data['slotStart'] as Timestamp?)?.toDate();
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => QueueTicketScreen(
          ticketNumber: id,
          queueNumber: (data['queuePosition'] as num?)?.toInt() ?? 0,
          windowNumber: (data['windowNumber'] as num?)?.toInt(),
          windowCount: (data['windowCount'] as num?)?.toInt(),
          scheduledAt: time,
          facilityName: data['facilityName'] as String? ?? '',
          arrivalMinutes: (data['arrivalMinutes'] as num?)?.toInt(),
          idNumber: nationalId,
          createdAt:
              (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
          estimatedWaiting: time == null
              ? '—'
              : '~${time.difference(DateTime.now()).inMinutes.clamp(0, 1440)} min',
          qrPayload:
              'DAWROK|ticket=$id|facility=${data['facilityId']}|queue=${data['queueId']}',
        ),
      ),
    );
    return true;
  } catch (e) {
    if (context.mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(e.toString().replaceFirst('Bad state: ', '')))),
      );
    return false;
  }
}
