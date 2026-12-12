import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'facility_queue_store.dart';
import '../services/queue_policy.dart';
import '../services/work_hours.dart';
import '../services/booking_hours.dart';
import '../services/service_info.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
Color get _blue => ac(Color(0xFF04A7EF));
Color get _lightBlue => bg(Color(0xFF4FAAF3));
Color get _dark => fg(Color(0xFF192337));
Color get _muted => fg(Color(0xFF94A5BE));
Color get _border => bd(Color(0xFFDEE6F0));
Color get _field => bg(Color(0xFFF7F9FC));

/// Modal used for both Add Queue and Edit Queue.
/// On a phone wide enough for the reference it is 393 x 753 logical pixels.
Future<FacilityQueueDraft?> showFacilityAddQueueSheet(
  BuildContext context, {
  FacilityQueue? editing,
  List<String> floors = const [],
  WorkHours? work,
  List<String> services = const [
    'General Service',
    'Appointments',
    'Customer Service',
    'Document Processing',
    'Other Service',
  ],
}) {
  return showModalBottomSheet<FacilityQueueDraft>(
    context: context,
    isScrollControlled: true,
    useSafeArea: false,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x55000000),
    builder: (sheetContext) {
      final media = MediaQuery.of(sheetContext);
      final maxHeight = math.max(0.0, media.size.height - media.padding.top - 8);
      return Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          width: math.min(393.0, media.size.width),
          height: math.min(753.0, maxHeight),
          child: _QueueSheetContent(editing: editing, services: services, floors: floors, work: work),
        ),
      );
    },
  );
}

class _QueueSheetContent extends StatefulWidget {
  final FacilityQueue? editing;
  final List<String> services;
  final List<String> floors;
  final WorkHours? work;

  const _QueueSheetContent({required this.editing, required this.services, this.floors = const [], this.work});

  @override
  State<_QueueSheetContent> createState() => _QueueSheetContentState();
}

class _QueueSheetContentState extends State<_QueueSheetContent> {
  String? _service;
  int _capacity = 50;
  int _rewardCapacity = 0;
  int _waitingMinutes = 15;
  int _windowCount = 0;
  TimeOfDay _from = const TimeOfDay(hour: 8, minute: 0);
  TimeOfDay _to = const TimeOfDay(hour: 13, minute: 30);
  bool _saving = false;
  bool _showServiceError = false;
  int _arrival = 15;
  int _grace = 10;
  int _notice = QueuePolicy.defaultNotice;
  int _ahead = 0;
  Set<int> _days = {...QueuePolicy.allDays};
  String _floor = '';
  final _about = TextEditingController();
  final _bring = TextEditingController();

  @override
  void dispose() {
    _about.dispose();
    _bring.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    final queue = widget.editing;
    _about.text = queue?.about ?? '';
    _bring.text = queue?.bring ?? '';
    final floors = widget.floors;
    final work = widget.work;
    if (queue == null && work != null) {
      // A new queue books across the whole working day until narrowed.
      _from = TimeOfDay(hour: work.start ~/ 60, minute: work.start % 60);
      _to = TimeOfDay(hour: work.end ~/ 60, minute: work.end % 60);
    }
    _floor = queue != null && floors.contains(queue.floor)
        ? queue.floor
        : (floors.isEmpty ? '' : floors.first);
    if (queue != null) {
      _service = queue.service;
      _capacity = queue.capacity;
      _rewardCapacity = queue.rewardCapacity;
      _waitingMinutes = queue.waitingMinutes;
      _windowCount = queue.windowCount;
      // Older queues had no booking hours: they took bookings all day.
      final hours = queue.bookingHours ?? const BookingHours(0, 1439);
      _from = TimeOfDay(hour: hours.opens ~/ 60, minute: hours.opens % 60);
      _to = TimeOfDay(hour: hours.closes ~/ 60, minute: hours.closes % 60);
      // Kept as saved, even a length no longer offered for new queues.
      _arrival = queue.policy.arrivalMinutes;
      _grace = queue.policy.graceMinutes;
      _notice = queue.policy.noticeMinutes;
      _ahead = queue.policy.bookAheadDays;
      _days = {...queue.policy.openDays};
    }
  }

  Future<void> _pickTime({required bool start}) async {
    final chosen = await showTimePicker(
      context: context,
      initialTime: start ? _from : _to,
      initialEntryMode: TimePickerEntryMode.dial,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false),
        child: child!,
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      if (start) {
        _from = chosen;
      } else {
        _to = chosen;
      }
    });
  }

  void _save() {
    if (_saving) return;
    if (_service == null) {
      setState(() => _showServiceError = true);
      return;
    }
    final work = widget.work;
    if (work == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
          tr('Set your facility’s working hours first from the home screen.'))));
      return;
    }
    if (facilityTimeInMinutes(_to) <= facilityTimeInMinutes(_from)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('End time must be later than start time'))),
      );
      return;
    }
    if (work.end - work.start < _arrival) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Working hours must fit at least one arrival window'))),
      );
      return;
    }
    if (_days.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Choose at least one working day'))),
      );
      return;
    }
    setState(() => _saving = true);
    Navigator.of(context).pop(FacilityQueueDraft(
      about: ServiceInfo.text(_about.text, ServiceInfo.aboutMax),
      bring: ServiceInfo.text(_bring.text, ServiceInfo.bringMax),
      floor: _floor,
      policy: QueuePolicy(
        arrivalMinutes: _arrival,
        graceMinutes: _grace,
        noticeMinutes: _notice,
        bookAheadDays: _ahead,
        openDays: (_days.toList()..sort()),
      ),
      service: _service!,
      windowCount: _windowCount,
      capacity: _capacity,
      rewardCapacity: _rewardCapacity,
      waitingMinutes: _waitingMinutes,
      // Arrival times are given inside the facility's working hours.
      shift: work.start < 12 * 60
          ? FacilityQueueShift.morning
          : FacilityQueueShift.evening,
      startsAt: TimeOfDay(hour: work.start ~/ 60, minute: work.start % 60),
      endsAt: TimeOfDay(hour: work.end ~/ 60, minute: work.end % 60),
      bookingHours: BookingHours(
          facilityTimeInMinutes(_from), facilityTimeInMinutes(_to)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final availableServices = <String>{...widget.services};
    if (_service != null) availableServices.add(_service!);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Container(
        decoration: BoxDecoration(
          color: bg(Colors.white),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 21),
            Container(
              width: 100,
              height: 5,
              decoration: BoxDecoration(
                color: bg(Colors.black),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            const SizedBox(height: 34),
            Text(
              tr(widget.editing == null ? 'Add Queue' : 'Edit Queue'),
              style: TextStyle(
                color: fg(Color(0xFF6BB8FA)),
                fontSize: 21,
                fontWeight: FontWeight.w400,
              ),
            ),
            const SizedBox(height: 28),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsetsDirectional.fromSTEB(35, 0, 35, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _servicePicker(availableServices.toList()),
                    if (_showServiceError) ...[
                      const SizedBox(height: 5),
                      Text(tr('Please choose a service'),
                        style: TextStyle(fontSize: 11, color: fg(Color(0xFFD73E4B)))),
                    ],
                    const SizedBox(height: 17),
                    _aboutCard(),
                    const SizedBox(height: 17),
                    Text(tr('Capacity:'), style: TextStyle(fontSize: 14.5, color: fg(Colors.black))),
                    const SizedBox(height: 8),
                    _capacityCard(),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(child: Text(tr('Service windows'))),
                      _stepButton(Icons.remove, () => setState(() => _windowCount = math.max(0, _windowCount - 1))),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(tr('$_windowCount'))),
                      _stepButton(Icons.add, () => setState(() => _windowCount = math.min(20, _windowCount + 1)), blue: true),
                    ]),
                    Text(tr(_windowCount == 0 ? 'No windows — direct queue service' : 'Employees are assigned automatically to vacant windows'), style: TextStyle(color: _muted, fontSize: 12)),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: Text(tr('Extra reward places'), style: TextStyle(color: _muted))),
                      _stepButton(Icons.remove, () => setState(() => _rewardCapacity = math.max(0, _rewardCapacity - 1))),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(tr('$_rewardCapacity'))),
                      _stepButton(Icons.add, () => setState(() => _rewardCapacity = math.min(1000, _rewardCapacity + 1)), blue: true),
                    ]),
                    const SizedBox(height: 17),
                    Text(
                      tr('Approximate waiting time:'),
                      style: TextStyle(fontSize: 14.5, color: fg(Colors.black)),
                    ),
                    const SizedBox(height: 8),
                    _waitingTimeCard(),
                    const SizedBox(height: 8),
                    _bookingWindowCard(),
                    const SizedBox(height: 18),
                    _policyCard(),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(35, 13, 35, keyboard > 0 ? 12 : 30),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: Icon(widget.editing == null ? Icons.add : Icons.check, size: 23),
                  label: Text(
                    tr(widget.editing == null ? 'Create Queue' : 'Save Changes'),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                  style: ElevatedButton.styleFrom(
                    foregroundColor: fg(Colors.white),
                    backgroundColor: _lightBlue,
                    elevation: 8,
                    shadowColor: const Color(0x4542BAE9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _servicePicker(List<String> services) {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: _field,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: _showServiceError ? bd(Color(0xFFD73E4B)) : _border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          value: _service,
          hint: Text(
            tr('choose the service to be organized'),
            style: TextStyle(color: _dark, fontSize: 14, fontWeight: FontWeight.w500),
            overflow: TextOverflow.ellipsis,
          ),
          icon: Icon(Icons.keyboard_arrow_down_rounded, color: fg(Color(0xFF607087))),
          items: services.map((service) => DropdownMenuItem(
            value: service,
            child: Text(tr(service), overflow: TextOverflow.ellipsis),
          )).toList(),
          onChanged: (value) => setState(() {
            _service = value;
            _showServiceError = false;
          }),
        ),
      ),
    );
  }

  Widget _capacityCard() {
    return _roundedField(
      height: 70,
      child: Row(
        children: [
          _circleIcon(Icons.groups_outlined),
          const SizedBox(width: 14),
          Text(tr('$_capacity'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: _dark)),
          const Spacer(),
          Flexible(
            flex: 2,
            child: Text(tr('Beneficiaries'), style: TextStyle(fontSize: 13, color: _muted), overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: 8),
          Container(
            decoration: BoxDecoration(
              color: bg(Colors.white),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _border),
            ),
            child: Row(
              children: [
                _stepButton(Icons.remove, () => setState(() => _capacity = math.max(1, _capacity - 1))),
                Container(height: 20, width: 1, color: _border),
                _stepButton(Icons.add, () => setState(() => _capacity = math.min(9999, _capacity + 1)), blue: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepButton(IconData icon, VoidCallback onPressed, {bool blue = false}) {
    return SizedBox(
      height: 33,
      width: 33,
      child: IconButton(
        icon: Icon(icon, size: 19, color: blue ? _blue : fg(Color(0xFF536179))),
        padding: EdgeInsets.zero,
        splashRadius: 19,
        onPressed: onPressed,
        tooltip: trOpt(blue ? 'Increase' : 'Decrease'),
      ),
    );
  }

  Widget _waitingTimeCard() {
    return _roundedField(
      height: 60,
      child: Row(
        children: [
          _circleIcon(Icons.access_time_rounded),
          const SizedBox(width: 13),
          Text(tr('$_waitingMinutes'), style: TextStyle(color: _dark, fontSize: 18, fontWeight: FontWeight.w700)),
          const Spacer(),
          Text(tr('mins'), style: TextStyle(fontSize: 13, color: fg(Color(0xFF63748E)))),
          const SizedBox(width: 7),
          for (final minutes in [10, 15, 30]) ...[
            _quickTimeButton(minutes),
            if (minutes != 30) const SizedBox(width: 4),
          ],
        ],
      ),
    );
  }

  Widget _quickTimeButton(int minutes) {
    final selected = _waitingMinutes == minutes;
    return InkWell(
      onTap: () => setState(() => _waitingMinutes = minutes),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        alignment: Alignment.center,
        height: 29,
        width: 39,
        decoration: BoxDecoration(
          color: selected ? bg(Color(0xFFEAF8FF)) : bg(Colors.white),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: selected ? bd(Color(0xFFADE1FD)) : _border),
        ),
        child: Text(
          tr('${minutes}m'),
          style: TextStyle(fontSize: 12, color: selected ? _blue : fg(Color(0xFF4D5C76)), fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _bookingWindowCard() {
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: bg(Colors.white),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: bd(Color(0xFFA9E5FD)), width: 2),
        boxShadow: const [BoxShadow(color: Color(0x0E00B7FF), blurRadius: 18, offset: Offset(0, 6))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 27,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: bg(Color(0xFFE2F5FE)), borderRadius: BorderRadius.circular(9)),
                child: Icon(Icons.punch_clock_rounded, color: fg(Color(0xFF008BD3)), size: 18),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr('Booking hours'),
                  style: TextStyle(fontSize: 12.5, color: _dark, fontWeight: FontWeight.bold),
                  maxLines: 2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            tr('When citizens can make a booking in this queue. Arrival times are given inside the facility’s working hours.'),
            style: TextStyle(fontSize: 11.5, color: _muted),
          ),
          const SizedBox(height: 10),
          _workHoursLine(),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsetsDirectional.fromSTEB(11, 12, 11, 12),
            decoration: BoxDecoration(
              color: bg(Colors.white),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: bd(Color(0xFFD9EEFA))),
            ),
            child: Row(
              children: [
                Expanded(child: _timeBox('Booking opens', _from, () => _pickTime(start: true))),
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 0, end: 0, top: 22),
                  child: Container(
                    width: 27,
                    height: 27,
                    decoration: BoxDecoration(color: bg(Color(0xFFF3FAFF)), shape: BoxShape.circle, border: Border.all(color: bd(Color(0xFFA4E2FB)))),
                    child: Icon(Icons.arrow_forward_rounded, color: _lightBlue, size: 19),
                  ),
                ),
                Expanded(child: _timeBox('Booking closes', _to, () => _pickTime(start: false))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Arrival window, grace time, days ahead and working days.
  Widget _policyCard() {
    // Saturday first, as the working week starts locally.
    const week = [6, 7, 1, 2, 3, 4, 5];
    const names = {
      1: 'Mon', 2: 'Tue', 3: 'Wed', 4: 'Thu', 5: 'Fri', 6: 'Sat', 7: 'Sun',
    };
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg(Colors.white),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Booking rules'), style: TextStyle(fontSize: 14.5,
              color: _dark, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          if (widget.floors.isNotEmpty) ...[
            _ruleTitle('Floor', 'Where citizens go for this service.'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final f in widget.floors)
                  ChoiceChip(
                    key: ValueKey('floor-$f'),
                    label: Text(f),
                    selected: f == _floor,
                    onSelected: (_) => setState(() => _floor = f),
                  ),
              ],
            ),
            const SizedBox(height: 14),
          ],
          _ruleTitle('Arrival window length',
              'Each ticket gets a time window of this length to arrive.'),
          _chips<int>(
              QueuePolicy.arrivalChoices.contains(_arrival)
                  ? QueuePolicy.arrivalChoices
                  : ([...QueuePolicy.arrivalChoices, _arrival]..sort()),
              _arrival, (v) => '${v}m',
              (v) => setState(() => _arrival = v), key: 'arrival'),
          const SizedBox(height: 14),
          _ruleTitle('Grace time',
              'Extra minutes after the arrival window before a called visitor counts as absent.'),
          _chips<int>(QueuePolicy.graceChoices, _grace, (v) => '${v}m',
              (v) => setState(() => _grace = v), key: 'grace'),
          const SizedBox(height: 14),
          _ruleTitle('Least time before arrival',
              'The earliest arrival time is at least this long after booking, so citizens have time to get here.'),
          _chips<int>(QueuePolicy.noticeChoices, _notice, (v) => '${v}m',
              (v) => setState(() => _notice = v), key: 'notice'),
          const SizedBox(height: 14),
          _ruleTitle('Book ahead', null),
          Row(children: [
            Expanded(child: Text(
              tr(_ahead == 0 ? 'Today only' : 'Up to $_ahead days ahead'),
              style: TextStyle(color: _dark, fontSize: 13.5))),
            _stepButton(Icons.remove, () => setState(() => _ahead = math.max(0, _ahead - 1))),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(tr('$_ahead'))),
            _stepButton(Icons.add, () => setState(() => _ahead = math.min(7, _ahead + 1)), blue: true),
          ]),
          const SizedBox(height: 14),
          _ruleTitle('Working days', null),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final d in week)
                FilterChip(
                  key: ValueKey('day-$d'),
                  label: Text(tr(names[d]!)),
                  selected: _days.contains(d),
                  // A chosen day must be obvious: filled blue with a tick.
                  showCheckmark: true,
                  checkmarkColor: _blue,
                  selectedColor: _blue.withValues(alpha: 0.16),
                  side: BorderSide(color: _days.contains(d) ? _blue : _border),
                  onSelected: (on) => setState(() {
                    if (on) {
                      _days.add(d);
                    } else if (_days.length > 1) {
                      _days.remove(d);
                    }
                  }),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// What the service is and what to bring, for citizens and the assistant.
  Widget _aboutCard() {
    InputDecoration box(String hint) => InputDecoration(
          hintText: tr(hint),
          hintStyle: TextStyle(fontSize: 12.5, color: _muted),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          counterStyle: TextStyle(fontSize: 10.5, color: _muted),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(11),
              borderSide: BorderSide(color: _border)),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(11),
              borderSide: BorderSide(color: _border)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(11),
              borderSide: BorderSide(color: _blue)),
        );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg(Colors.white),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('About the service'), style: TextStyle(fontSize: 14.5,
              color: _dark, fontWeight: FontWeight.bold)),
          Text(tr('Optional. Citizens see it, and the assistant uses it to answer their questions.'),
              style: TextStyle(fontSize: 11.5, color: _muted)),
          const SizedBox(height: 12),
          _ruleTitle('What the service is', null),
          TextField(
            key: const ValueKey('service-about'),
            controller: _about,
            minLines: 2,
            maxLines: 4,
            maxLength: ServiceInfo.aboutMax,
            style: TextStyle(fontSize: 13.5, color: _dark),
            decoration: box('For example: opening a current or savings account.'),
          ),
          const SizedBox(height: 6),
          _ruleTitle('What to bring', null),
          TextField(
            key: const ValueKey('service-bring'),
            controller: _bring,
            minLines: 1,
            maxLines: 3,
            maxLength: ServiceInfo.bringMax,
            style: TextStyle(fontSize: 13.5, color: _dark),
            decoration: box('For example: ID card and proof of address.'),
          ),
        ],
      ),
    );
  }

  Widget _ruleTitle(String title, String? help) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr(title), style: TextStyle(fontSize: 13, color: _dark,
                fontWeight: FontWeight.w600)),
            if (help != null)
              Text(tr(help), style: TextStyle(fontSize: 11.5, color: _muted)),
          ],
        ),
      );

  Widget _chips<T>(List<T> values, T selected, String Function(T) label,
          ValueChanged<T> onTap, {required String key}) =>
      Wrap(
        spacing: 6,
        children: [
          for (final v in values)
            ChoiceChip(
              key: ValueKey('$key-$v'),
              label: Text(tr(label(v))),
              selected: v == selected,
              onSelected: (_) => onTap(v),
            ),
        ],
      );

  Widget _timeBox(String title, TimeOfDay time, VoidCallback onTap) {
    return Column(
      children: [
        Text(tr(title), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg(Color(0xFF657690)))),
        const SizedBox(height: 6),
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(9),
          child: Container(
            height: 59,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _field,
              border: Border.all(color: _border),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(tr(facilityTimeText(time)), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: _dark)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// The facility's working hours, with a shortcut to book across all of them.
  Widget _workHoursLine() {
    final work = widget.work;
    if (work == null) {
      return Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: bg(Color(0xFFFFF4E5)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          tr('Set your facility’s working hours first from the home screen.'),
          style: TextStyle(fontSize: 12, color: fg(Color(0xFF9A5B00)), fontWeight: FontWeight.w600),
        ),
      );
    }
    final whole = facilityTimeInMinutes(_from) == work.start &&
        facilityTimeInMinutes(_to) == work.end;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Icon(Icons.business_center_outlined, size: 16, color: _muted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              tr('Working hours: ${work.label}'),
              style: TextStyle(fontSize: 12, color: _dark, fontWeight: FontWeight.w600),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        ChoiceChip(
          key: const ValueKey('whole-day'),
          label: Text(tr('Same as working hours')),
          selected: whole,
          onSelected: (_) => setState(() {
            _from = TimeOfDay(hour: work.start ~/ 60, minute: work.start % 60);
            _to = TimeOfDay(hour: work.end ~/ 60, minute: work.end % 60);
          }),
        ),
      ],
    );
  }

  Widget _circleIcon(IconData icon) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(color: bg(Color(0xFFE8F6FE)), shape: BoxShape.circle),
      child: Icon(icon, color: _blue, size: 19),
    );
  }

  Widget _roundedField({required double height, required Widget child}) {
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: _field,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: _border),
        boxShadow: const [BoxShadow(color: Color(0x0B334E68), offset: Offset(0, 2), blurRadius: 3)],
      ),
      child: child,
    );
  }
}
