import 'package:craftsky_app/shared/observability/diagnostic_failure.dart';
import 'package:flutter/foundation.dart';

@immutable
final class PostLanguageSelection {
  new _(List<String> values) : values = List.unmodifiable(values) {
    if (values.isEmpty ||
        values.length > 3 ||
        values.toSet().length != values.length) {
      throw DiagnosticStateError(
        'A post must have one to three distinct languages',
      );
    }
  }

  factory fromPrimary(String primaryLanguage) =>
      PostLanguageSelection._([primaryLanguage]);

  /// Existing posts, drafts and schedules may lack language tags.
  factory fromValues(List<String> values) =>
      PostLanguageSelection._(values.isEmpty ? const ['en'] : values);

  final List<String> values;

  PostLanguageSelection add(String language) {
    if (values.contains(language) || values.length == 3) {
      throw DiagnosticStateError(
        'A post must have one to three distinct languages',
      );
    }
    return PostLanguageSelection._(
      [...values, language],
    );
  }

  PostLanguageSelection remove(String language) {
    if (!values.contains(language) || values.length == 1) {
      throw DiagnosticStateError(
        'A post must have one to three distinct languages',
      );
    }
    return PostLanguageSelection._(
      [
        for (final value in values)
          if (value != language) value,
      ],
    );
  }
}
