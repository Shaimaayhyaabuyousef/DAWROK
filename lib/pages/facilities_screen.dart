import '../services/queue_schedule.dart';
import '../services/facility_groups.dart';
import 'citizen_facility_scanner.dart';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/read_cache.dart';

import 'center_details_screen.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
import 'photo_picker_sheet.dart';
class FacilitiesScreen extends StatefulWidget {
  final String reward;

  /// When set, only this organization's branches are listed.
  final String? orgId;
  final String orgName;
  const FacilitiesScreen({super.key, this.reward = 'none', this.orgId, this.orgName = ''});
  @override
  State<FacilitiesScreen> createState() => _FacilitiesScreenState();
}

class _FacilitiesScreenState extends State<FacilitiesScreen> {
  String? _categoryId;
  String _search = '';
  // Cards shown; each card listens to its facility's queues, so the list
  // grows 20 at a time instead of opening a listener per facility.
  static const _page = 20;
  int _shown = _page;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bg(Colors.white),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Container(
            margin: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconButton(
                  padding: EdgeInsets.zero,
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.arrow_back_ios),
                ),
                const SizedBox(height: 10),
                if (widget.orgId != null) ...[
                  Text(widget.orgName, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: fg(Color(0xFF192337)))),
                  Text(tr('Choose a branch'), style: TextStyle(color: fg(Colors.grey[600]!))),
                  const SizedBox(height: 12),
                ],
                TextField(
                  onChanged: (v) =>
                      setState(() {
                        _search = v.trim().toLowerCase();
                        _shown = _page;
                      }),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search, color: Colors.blue),
                    suffixIcon: IconButton(
                      tooltip: tr('Scan facility QR'),
                      onPressed: () => openFacilityScanner(context),
                      icon: const Icon(Icons.qr_code_scanner_rounded, color: Colors.blue),
                    ),
                    hintText: tr('Search facilities'),
                    filled: true,
                    fillColor: bg(Colors.grey[100]!),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(30),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                // Categories change only when the administrator edits them:
                // read once every 10 minutes, not kept open.
                FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  future: ReadCache.get(
                    'facility_categories',
                    const Duration(minutes: 10),
                    () => FirebaseFirestore.instance
                        .collection('facility_categories')
                        .where('isActive', isEqualTo: true)
                        .get(),
                  ),
                  builder: (context, snapshot) {
                    final categories = snapshot.data?.docs ?? [];
                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          GestureDetector(
                            onTap: () => setState(() {
                              _categoryId = null;
                              _shown = _page;
                            }),
                            child: _filterChip(
                              Icons.business,
                              'All Facilities',
                              selected: _categoryId == null,
                            ),
                          ),
                          for (final category in categories) ...[
                            const SizedBox(width: 10),
                            GestureDetector(
                              onTap: () =>
                                  setState(() {
                                    _categoryId = category.id;
                                    _shown = _page;
                                  }),
                              child: _filterChip(
                                Icons.business_outlined,
                                category.data()['name'] as String? ??
                                    'Category',
                                selected: _categoryId == category.id,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: bg(Colors.grey[100]!),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(tr('Sort: '), style: TextStyle(color: fg(Colors.grey[600]!))),
                      Text(
                        tr('Closest geographically'),
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const Icon(Icons.keyboard_arrow_down, size: 18),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: FirebaseFirestore.instance
                      .collection('facilities')
                      .where('isActive', isEqualTo: true)
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError)
                      return Text(tr('Unable to load facilities.'));
                    if (!snapshot.hasData)
                      return const Center(child: CircularProgressIndicator());
                    final docs = {for (final d in snapshot.data!.docs) d.id: d};
                    final matching = snapshot.data!.docs.where((d) {
                      final info = d.data();
                      final matchesCategory =
                          _categoryId == null ||
                          info['categoryId'] == _categoryId;
                      final inOrg = widget.orgId == null ||
                          orgIdOf(info) == widget.orgId;
                      return matchesCategory && inOrg &&
                          facilityMatches(info, _search);
                    }).toList();
                    // Branches of one organization show as one card; inside
                    // an organization every branch is listed on its own.
                    final filtered = widget.orgId != null
                        ? [for (final d in matching) FacilityEntry.single(d.id, d.data())]
                        : groupByOrganization(
                            [for (final d in matching) MapEntry(d.id, d.data())]);
                    if (filtered.isEmpty) {
                      return Padding(
                        padding: EdgeInsets.symmetric(vertical: 50),
                        child: Center(
                          child: Text(tr('No facilities available yet.')),
                        ),
                      );
                    }
                    return Column(
                      children: [
                        for (final entry in filtered.take(_shown)) ...[
                          entry.isGroup
                              ? _organizationCard(context, entry)
                              : _liveFacilityCard(context, docs[entry.id]!,
                                  branchView: widget.orgId != null),
                          const SizedBox(height: 15),
                        ],
                        if (filtered.length > _shown)
                          TextButton(
                            onPressed: () => setState(() => _shown += _page),
                            child: Text(tr('Show more')),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _liveFacilityCard(
    BuildContext context,
    QueryDocumentSnapshot<Map<String, dynamic>> doc, {
    bool branchView = false,
  }) {
    final data = doc.data();
    final branch = (data['branchName'] as String? ?? '').trim();
    final online = data['isOnline'] == true;
    Widget card(String from, String to,
            {List<String> services = const [], String state = 'Closed now', bool bookable = false}) =>
        _facilityCard(
      context,
      facilityId: doc.id,
      icon: Icons.business_outlined,
      name: data['name'] as String? ?? '',
      title: branchView && branch.isNotEmpty ? branch : null,
      verified: false,
      isOpen: online,
      rating: '—',
      address: (data['address'] as String?)?.trim().isNotEmpty == true
          ? data['address'] as String
          : 'Address not added yet',
      from: from,
      to: to,
      services: services,
      bookingState: state,
      bookable: bookable,
    );
    if (!online) return card('Closed', 'Closed');
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: doc.reference
          .collection('queues')
          .where('isActive', isEqualTo: true)
          .where('archived', isEqualTo: false)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return card('Unavailable', 'Unavailable', state: 'Unavailable');
        if (!snapshot.hasData) return card('Loading…', 'Loading…', state: 'Loading…');
        final queues = snapshot.data!.docs;
        if (queues.isEmpty) return card('—', '—', state: 'No services yet');
        final names = <String>[
          for (final q in queues)
            if ((q.data()['service'] as String?)?.trim().isNotEmpty == true)
              q.data()['service'] as String,
        ].toSet().toList();
        final starts =
            queues
                .map((q) => (q.data()['startsAtMinutes'] as num?)?.toInt())
                .whereType<int>()
                .toList()
              ..sort();
        final ends =
            queues
                .map((q) => (q.data()['endsAtMinutes'] as num?)?.toInt())
                .whereType<int>()
                .toList()
              ..sort();
        return card(
          starts.isEmpty ? 'Not set' : QueueSchedule.clock(starts.first),
          ends.isEmpty ? 'Not set' : QueueSchedule.clock(ends.last),
          services: names,
          state: 'Booking available',
          bookable: true,
        );
      },
    );
  }

  Widget _organizationCard(BuildContext context, FacilityEntry entry) => OrganizationCard(
        entry: entry,
        onTap: () => Navigator.push(context, MaterialPageRoute<void>(
          builder: (_) => FacilitiesScreen(
            reward: widget.reward, orgId: entry.orgId, orgName: entry.orgName),
        )),
      );

  Widget _filterChip(IconData icon, String label, {bool selected = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: selected ? Colors.blue : bg(Colors.white),
        borderRadius: BorderRadius.circular(25),
        border: Border.all(color: selected ? Colors.blue : bd(Colors.grey[300]!)!),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: selected ? fg(Colors.white) : fg(Colors.grey[700]!),
          ),
          const SizedBox(width: 6),
          Text(
            tr(label),
            style: TextStyle(
              color: selected ? fg(Colors.white) : fg(Colors.grey[700]!),
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _facilityCard(
    BuildContext context, {
    required IconData icon,
    required String name,
    String? title,
    String? facilityId,
    bool verified = false,
    bool medicalBadge = false,
    bool isOpen = true,
    String? status,
    required String rating,
    required String address,
    required String from,
    required String to,
    List<String> services = const [],
    String bookingState = 'Booking available',
    bool bookable = true,
    int? claimed,
    int? capacity,
    int registeredCount = 48,
    int minWaitingMinutes = 15,
    int maxWaitingMinutes = 20,
    int occupancyPercent = 65,
  }) {
    return Material(
      color: bg(Colors.white),
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => CenterDetailsScreen(
                reward: widget.reward,
                name: name,
                facilityId: facilityId,
                address: address,
                rating: rating,
                openingFrom: from,
                openingTo: to,
                status: status,
                isOpen: isOpen,
                verified: verified,
                registeredCount: registeredCount,
                minWaitingMinutes: minWaitingMinutes,
                maxWaitingMinutes: maxWaitingMinutes,
                occupancyPercent: occupancyPercent,
              ),
            ),
          );
        },
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            border: Border.all(color: bd(Colors.grey[200]!)!),
            borderRadius: BorderRadius.circular(15),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  FacilityLogo(
                    facilityId: facilityId,
                    fallback: Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: Colors.blue[50],
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon, color: Colors.blue),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                tr(title ?? name),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (verified)
                              const Icon(
                                Icons.verified,
                                color: Colors.blue,
                                size: 18,
                              ),
                            if (medicalBadge) ...[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.blue[50],
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  tr('Medical'),
                                  style: TextStyle(
                                    color: Colors.blue,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (status != null)
                          Text(
                            tr(status),
                            style: TextStyle(color: fg(Colors.grey[600]!)),
                          ),
                        if (services.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Row(
                              children: [
                                Icon(Icons.layers_outlined, color: fg(Colors.grey[600]!), size: 15),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    services.length <= 2
                                        ? services.map(tr).join(' · ')
                                        : '${services.take(2).map(tr).join(' · ')} ${tr('+${services.length - 2} more')}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: fg(Colors.grey[700]!), fontSize: 12.5),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.blue[50],
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.location_on_outlined,
                          color: Colors.blue,
                          size: 18,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('Address'),
                                style: TextStyle(color: fg(Colors.grey[600]!)),
                              ),
                              Text(
                                tr(address),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: bookable ? bg(Color(0xFFE8F5E9)) : bg(Color(0xFFF1F3F6)),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            tr(bookingState),
                            style: TextStyle(
                              color: bookable ? fg(Color(0xFF2E7D32)) : fg(Colors.grey[700]!),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (claimed != null && capacity != null) ...[
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              tr('Quota Capacity ($claimed/$capacity claimed)'),
                              style: TextStyle(
                                color: fg(Colors.grey[600]!),
                                fontSize: 12,
                              ),
                            ),
                          ),
                          Text(
                            tr('${((claimed / capacity) * 100).round()}% Filled'),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: LinearProgressIndicator(
                          value: (claimed / capacity)
                              .clamp(0.0, 1.0)
                              .toDouble(),
                          backgroundColor: Colors.blue[100],
                          color: Colors.blue,
                          minHeight: 6,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('From'),
                              style: TextStyle(color: fg(Colors.grey[600]!)),
                            ),
                            Text(
                              tr(from),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.blue,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 20),
                        Container(
                          width: 1,
                          height: 30,
                          color: bg(Colors.grey[300]!),
                        ),
                        const SizedBox(width: 20),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('To'),
                              style: TextStyle(color: fg(Colors.grey[600]!)),
                            ),
                            Text(
                              tr(to),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        const Icon(
                          Icons.arrow_forward_ios,
                          size: 14,
                          color: Colors.blue,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  tr('Tap to view details'),
                  style: TextStyle(
                    color: Colors.blue,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An organization with several branches: one card that opens its branches.
class OrganizationCard extends StatelessWidget {
  final FacilityEntry entry;
  final VoidCallback onTap;
  const OrganizationCard({super.key, required this.entry, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final n = entry.branchIds.length;
    return Material(
      color: bg(Colors.white),
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        key: ValueKey('org-${entry.orgId}'),
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            border: Border.all(color: bd(Colors.grey[200]!)!),
            borderRadius: BorderRadius.circular(15),
          ),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: bg(Color(0xFFE8F4FF)),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.account_tree_outlined, color: Colors.blue),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.orgName, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: fg(Color(0xFF192337)))),
                const SizedBox(height: 3),
                Text(tr('$n branches · Choose the closest'),
                    style: TextStyle(color: fg(Colors.grey[600]!), fontSize: 12.5)),
              ],
            )),
            const Icon(Icons.chevron_right, color: Colors.blue),
          ]),
        ),
      ),
    );
  }
}
