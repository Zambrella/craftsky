part of 'editor.dart';

/// Bind each operation key to an immutable snapshot, including deletion (null).
class _CollectionMutation {
  String? _payload;
  late String _operation;

  Future<void> submit(
    CollectionApi api,
    Json? old,
    Json? record, {
    required bool replay,
  }) async {
    if (!replay) {
      final encoded = jsonEncode(record);
      if (encoded != _payload) {
        _payload = encoded;
        _operation = newPdsMutationOperationKey();
      }
    }
    await api.write(
      operation: _operation,
      old: old,
      record: jsonDecode(_payload!) as Json?,
    );
  }
}
