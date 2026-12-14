final class BlueskyCrossPostRequest {
  const new({required this.text, this.facets});

  final String text;
  final List<Map<String, dynamic>>? facets;

  Map<String, Object?> toMap() => {'text': text, 'facets': ?facets};

  @override
  String toString() => 'BlueskyCrossPostRequest(<redacted>)';
}

enum BlueskyCrossPostOutcome {
  posted,
  failed,
  permissionRequired,
  projectRestricted,
  unconfirmed;

  static BlueskyCrossPostOutcome fromResponse(Object? value) => switch (value) {
    {'status': 'posted'} => posted,
    {'status': 'failed', 'reason': 'permission_required'} => permissionRequired,
    {'status': 'failed', 'reason': 'project_restricted'} => projectRestricted,
    {'status': 'failed'} => failed,
    _ => unconfirmed,
  };
}
