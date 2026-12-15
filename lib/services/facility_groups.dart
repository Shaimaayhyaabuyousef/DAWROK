/// One line in the citizen's facility list: a single facility, or an
/// organization with several branches shown as one card.
class FacilityEntry {
  final String id;
  final Map<String, dynamic> data;

  /// Set when this entry stands for an organization's branches.
  final String? orgId;
  final String orgName;
  final List<String> branchIds;

  const FacilityEntry.single(this.id, this.data)
      : orgId = null,
        orgName = '',
        branchIds = const [];

  const FacilityEntry.group({
    required String this.orgId,
    required this.orgName,
    required this.branchIds,
    required this.data,
  }) : id = orgId;

  bool get isGroup => orgId != null;
}

/// The organization a facility belongs to, or null for a lone facility.
String? orgIdOf(Map<String, dynamic> data) {
  final id = data['orgId'];
  return id is String && id.isNotEmpty ? id : null;
}

/// Groups branches of one organization into a single entry, in the order the
/// first branch of each appears. An organization with one listed branch shows
/// that branch as an ordinary facility.
List<FacilityEntry> groupByOrganization(
    List<MapEntry<String, Map<String, dynamic>>> facilities) {
  final byOrg = <String, List<MapEntry<String, Map<String, dynamic>>>>{};
  for (final f in facilities) {
    final org = orgIdOf(f.value);
    if (org != null) (byOrg[org] ??= []).add(f);
  }
  final out = <FacilityEntry>[];
  final done = <String>{};
  for (final f in facilities) {
    final org = orgIdOf(f.value);
    if (org == null || byOrg[org]!.length < 2) {
      out.add(FacilityEntry.single(f.key, f.value));
      continue;
    }
    if (!done.add(org)) continue;
    final branches = byOrg[org]!;
    final name = (f.value['orgName'] as String? ?? '').trim();
    out.add(FacilityEntry.group(
      orgId: org,
      orgName: name.isEmpty ? (f.value['name'] as String? ?? '') : name,
      branchIds: [for (final b in branches) b.key],
      data: f.value,
    ));
  }
  return out;
}

/// Whether a facility matches the citizen's search text, by its own name,
/// branch name or organization name.
bool facilityMatches(Map<String, dynamic> data, String search) {
  if (search.isEmpty) return true;
  for (final k in ['name', 'branchName', 'orgName']) {
    if ((data[k] as String? ?? '').toLowerCase().contains(search)) return true;
  }
  return false;
}
