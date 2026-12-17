import 'dart:convert';

import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/theme/brand_text_field.dart';
import 'package:flutter/services.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:material_ui/material_ui.dart';

class CraftskyTextInput extends StatelessWidget {
  const new({
    required this.label,
    super.key,
    this.controller,
    this.initialValue,
    this.focusNode,
    this.hintText,
    this.helperText,
    this.errorText,
    this.textFieldKey,
    this.enabled = true,
    this.keyboardType,
    this.textInputAction,
    this.inputFormatters,
    this.autofillHints,
    this.maxLength,
    this.maxBytes,
    this.minLines,
    this.maxLines = 1,
    this.textCapitalization = TextCapitalization.none,
    this.required = false,
    this.requiredLabel = 'required',
    this.onChanged,
    this.onSubmitted,
  }) : assert(
         controller == null || initialValue == null,
         'Provide either controller or initialValue, not both.',
       );

  final String label;
  final TextEditingController? controller;
  final String? initialValue;
  final FocusNode? focusNode;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final Key? textFieldKey;
  final bool enabled;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final List<TextInputFormatter>? inputFormatters;
  final Iterable<String>? autofillHints;
  final int? maxLength;
  final int? maxBytes;
  final int? minLines;
  final int? maxLines;
  final TextCapitalization textCapitalization;
  final bool required;
  final String requiredLabel;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return BrandTextField(
      label: label,
      controller: controller,
      initialValue: initialValue,
      focusNode: focusNode,
      hintText: hintText,
      helperText: helperText,
      errorText: errorText,
      textFieldKey: textFieldKey,
      enabled: enabled,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      inputFormatters: inputFormatters,
      autofillHints: autofillHints,
      maxLength: maxLength,
      maxBytes: maxBytes,
      minLines: minLines,
      maxLines: maxLines,
      textCapitalization: textCapitalization,
      required: required,
      requiredLabel: requiredLabel,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
    );
  }
}

class CraftskyMultilineTextInput extends CraftskyTextInput {
  const new({
    required super.label,
    super.key,
    super.controller,
    super.initialValue,
    super.focusNode,
    super.hintText,
    super.helperText,
    super.errorText,
    super.textFieldKey,
    super.enabled,
    super.inputFormatters,
    super.autofillHints,
    super.maxLength,
    super.maxBytes,
    super.textCapitalization = TextCapitalization.sentences,
    super.minLines = 3,
    super.maxLines = 6,
    super.textInputAction = TextInputAction.newline,
    super.onChanged,
    super.onSubmitted,
  }) : super(keyboardType: TextInputType.multiline);
}

/// A CraftSky text input registered with an ordinary [Form].
///
/// Use this in forms that do not use `flutter_form_builder`; it keeps the
/// branded field presentation while participating in [FormState.validate].
class CraftskyTextFormField extends StatelessWidget {
  const new({
    required this.label,
    super.key,
    this.controller,
    this.initialValue,
    this.focusNode,
    this.hintText,
    this.helperText,
    this.textFieldKey,
    this.enabled = true,
    this.required = false,
    this.requiredLabel = 'required',
    this.validator,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.inputFormatters,
    this.autofillHints,
    this.minLines,
    this.maxLines = 1,
    this.maxLength,
    this.maxBytes,
    this.onChanged,
    this.onSubmitted,
  }) : assert(
         controller == null || initialValue == null,
         'Provide either controller or initialValue, not both.',
       );

  final String label;
  final TextEditingController? controller;
  final String? initialValue;
  final FocusNode? focusNode;
  final String? hintText;
  final String? helperText;
  final Key? textFieldKey;
  final bool enabled;
  final bool required;
  final String requiredLabel;
  final FormFieldValidator<String>? validator;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final List<TextInputFormatter>? inputFormatters;
  final Iterable<String>? autofillHints;
  final int? minLines;
  final int? maxLines;
  final int? maxLength;
  final int? maxBytes;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return FormField<String>(
      initialValue: controller?.text ?? initialValue ?? '',
      enabled: enabled,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (value) =>
          _validateText(context, value, validator, maxLength, maxBytes),
      builder: (field) => CraftskyTextInput(
        label: label,
        controller: controller,
        initialValue: controller == null ? field.value : null,
        focusNode: focusNode,
        hintText: hintText,
        helperText: field.errorText == null ? helperText : null,
        errorText: field.errorText,
        textFieldKey: textFieldKey,
        enabled: field.widget.enabled,
        keyboardType: keyboardType,
        textInputAction: textInputAction,
        textCapitalization: textCapitalization,
        required: required,
        requiredLabel: requiredLabel,
        inputFormatters: inputFormatters,
        autofillHints: autofillHints,
        minLines: minLines,
        maxLines: maxLines,
        maxLength: maxLength,
        maxBytes: maxBytes,
        onChanged: (value) {
          field.didChange(value);
          onChanged?.call(value);
        },
        onSubmitted: onSubmitted,
      ),
    );
  }
}

class CraftskyMultilineTextFormField extends CraftskyTextFormField {
  const new({
    required super.label,
    super.key,
    super.controller,
    super.initialValue,
    super.focusNode,
    super.hintText,
    super.helperText,
    super.textFieldKey,
    super.enabled,
    super.required,
    super.validator,
    super.inputFormatters,
    super.autofillHints,
    super.minLines = 3,
    super.maxLines = 6,
    super.maxLength,
    super.maxBytes,
    super.textCapitalization = TextCapitalization.sentences,
    super.onChanged,
    super.onSubmitted,
  }) : super(
         keyboardType: TextInputType.multiline,
         textInputAction: TextInputAction.newline,
       );
}

enum CraftskyNumberInputMode { integer, decimal }

class CraftskyNumberInput extends StatefulWidget {
  const new({
    required this.label,
    super.key,
    this.controller,
    this.initialValue,
    this.focusNode,
    this.hintText,
    this.helperText,
    this.errorText,
    this.prefixText,
    this.suffixText,
    this.textFieldKey,
    this.enabled = true,
    this.mode = CraftskyNumberInputMode.decimal,
    this.onChanged,
    this.onSubmitted,
  }) : assert(
         controller == null || initialValue == null,
         'Provide either controller or initialValue, not both.',
       );

  final String label;
  final TextEditingController? controller;
  final num? initialValue;
  final FocusNode? focusNode;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final String? prefixText;
  final String? suffixText;
  final Key? textFieldKey;
  final bool enabled;
  final CraftskyNumberInputMode mode;
  final ValueChanged<num?>? onChanged;
  final ValueChanged<num?>? onSubmitted;

  @override
  State<CraftskyNumberInput> createState() => _CraftskyNumberInputState();
}

class _CraftskyNumberInputState extends State<CraftskyNumberInput> {
  TextEditingController? _internalController;

  TextEditingController get _controller =>
      widget.controller ??
      (_internalController ??= TextEditingController(text: _formatInitial()));

  String _formatInitial() => switch (widget.initialValue) {
    final int value => value.toString(),
    final num value => value.toString(),
    null => '',
  };

  @override
  void didUpdateWidget(covariant CraftskyNumberInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller == null &&
        oldWidget.initialValue != widget.initialValue) {
      final value = _formatInitial();
      if (_controller.text != value) {
        _controller.value = TextEditingValue(
          text: value,
          selection: TextSelection.collapsed(offset: value.length),
        );
      }
    }
  }

  @override
  void dispose() {
    _internalController?.dispose();
    super.dispose();
  }

  List<TextInputFormatter> get _inputFormatters {
    return switch (widget.mode) {
      CraftskyNumberInputMode.integer => [_NumberTextInputFormatter.integer()],
      CraftskyNumberInputMode.decimal => [_NumberTextInputFormatter.decimal()],
    };
  }

  num? _parse(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed == '-' || trimmed == '.') return null;
    return switch (widget.mode) {
      CraftskyNumberInputMode.integer => int.tryParse(trimmed),
      CraftskyNumberInputMode.decimal => num.tryParse(trimmed),
    };
  }

  @override
  Widget build(BuildContext context) {
    return BrandTextField(
      label: widget.label,
      controller: _controller,
      focusNode: widget.focusNode,
      hintText: widget.hintText,
      helperText: widget.helperText,
      errorText: widget.errorText,
      prefixText: widget.prefixText,
      suffixText: widget.suffixText,
      textFieldKey: widget.textFieldKey,
      enabled: widget.enabled,
      keyboardType: TextInputType.numberWithOptions(
        decimal: widget.mode == CraftskyNumberInputMode.decimal,
        signed: true,
      ),
      textInputAction: TextInputAction.next,
      inputFormatters: _inputFormatters,
      onChanged: (value) => widget.onChanged?.call(_parse(value)),
      onSubmitted: (value) => widget.onSubmitted?.call(_parse(value)),
    );
  }
}

class _NumberTextInputFormatter extends TextInputFormatter {
  new _(this._pattern);

  factory integer() {
    return _NumberTextInputFormatter._(RegExp(r'^-?\d*$'));
  }

  factory decimal() {
    return _NumberTextInputFormatter._(RegExp(r'^-?\d*\.?\d*$'));
  }

  final RegExp _pattern;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return _pattern.hasMatch(newValue.text) ? newValue : oldValue;
  }
}

class CraftskyFormTextField extends StatelessWidget {
  const new({
    required this.name,
    required this.label,
    super.key,
    this.controller,
    this.focusNode,
    this.initialValue,
    this.hintText,
    this.helperText,
    this.enabled = true,
    this.validator,
    this.autovalidateMode = AutovalidateMode.onUserInteraction,
    this.keyboardType,
    this.textInputAction,
    this.inputFormatters,
    this.autofillHints,
    this.minLines,
    this.maxLines = 1,
    this.maxLength,
    this.maxBytes,
    this.textCapitalization = TextCapitalization.none,
    this.onChanged,
    this.onSubmitted,
    this.textFieldKey,
  }) : assert(
         controller == null || initialValue == null,
         'Provide either controller or initialValue, not both.',
       );

  final String name;
  final String label;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? initialValue;
  final String? hintText;
  final String? helperText;
  final bool enabled;
  final FormFieldValidator<String>? validator;
  final AutovalidateMode autovalidateMode;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final List<TextInputFormatter>? inputFormatters;
  final Iterable<String>? autofillHints;
  final int? minLines;
  final int? maxLines;
  final int? maxLength;
  final int? maxBytes;
  final TextCapitalization textCapitalization;
  final ValueChanged<String?>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Key? textFieldKey;

  @override
  Widget build(BuildContext context) {
    return FormBuilderField<String>(
      name: name,
      initialValue: initialValue ?? controller?.text,
      enabled: enabled,
      focusNode: focusNode,
      autovalidateMode: autovalidateMode,
      validator: (value) =>
          _validateText(context, value, validator, maxLength, maxBytes),
      builder: (field) {
        return _CraftskyFormTextAdapter(
          field: field,
          label: label,
          controller: controller,
          // FormBuilder allocates a focus node when none is provided.
          // Share it with the text input so validation sees its focus.
          focusNode:
              (field as FormBuilderFieldState<FormBuilderField<String>, String>)
                  .effectiveFocusNode,
          hintText: hintText,
          helperText: helperText,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          inputFormatters: inputFormatters,
          autofillHints: autofillHints,
          minLines: minLines,
          maxLines: maxLines,
          maxLength: maxLength,
          maxBytes: maxBytes,
          textCapitalization: textCapitalization,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          textFieldKey: textFieldKey,
        );
      },
    );
  }
}

class CraftskyFormMultilineTextField extends CraftskyFormTextField {
  const new({
    required super.name,
    required super.label,
    super.key,
    super.controller,
    super.focusNode,
    super.initialValue,
    super.hintText,
    super.helperText,
    super.enabled,
    super.validator,
    super.inputFormatters,
    super.autofillHints,
    super.textInputAction = TextInputAction.newline,
    super.minLines = 3,
    super.maxLines = 6,
    super.maxLength,
    super.maxBytes,
    super.textCapitalization = TextCapitalization.sentences,
    super.onChanged,
    super.onSubmitted,
    super.textFieldKey,
  }) : super(keyboardType: TextInputType.multiline);
}

class _CraftskyFormTextAdapter extends StatefulWidget {
  const new({
    required this.field,
    required this.label,
    required this.controller,
    required this.focusNode,
    required this.hintText,
    required this.helperText,
    required this.keyboardType,
    required this.textInputAction,
    required this.inputFormatters,
    required this.autofillHints,
    required this.minLines,
    required this.maxLines,
    required this.maxLength,
    required this.maxBytes,
    required this.textCapitalization,
    required this.onChanged,
    required this.onSubmitted,
    required this.textFieldKey,
  });

  final FormFieldState<String> field;
  final String label;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hintText;
  final String? helperText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final List<TextInputFormatter>? inputFormatters;
  final Iterable<String>? autofillHints;
  final int? minLines;
  final int? maxLines;
  final int? maxLength;
  final int? maxBytes;
  final TextCapitalization textCapitalization;
  final ValueChanged<String?>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Key? textFieldKey;

  @override
  State<_CraftskyFormTextAdapter> createState() =>
      _CraftskyFormTextAdapterState();
}

class _CraftskyFormTextAdapterState extends State<_CraftskyFormTextAdapter> {
  TextEditingController? _internalController;

  TextEditingController get _controller =>
      widget.controller ??
      (_internalController ??= TextEditingController(text: widget.field.value));

  @override
  void didUpdateWidget(covariant _CraftskyFormTextAdapter oldWidget) {
    super.didUpdateWidget(oldWidget);
    final value = widget.field.value ?? '';
    if (_controller.text != value) {
      _controller.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
    }
  }

  @override
  void dispose() {
    _internalController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CraftskyTextInput(
      label: widget.label,
      controller: _controller,
      focusNode: widget.focusNode,
      hintText: widget.hintText,
      helperText: widget.helperText,
      errorText: widget.field.errorText,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      inputFormatters: widget.inputFormatters,
      autofillHints: widget.autofillHints,
      minLines: widget.minLines,
      maxLines: widget.maxLines,
      maxLength: widget.maxLength,
      maxBytes: widget.maxBytes,
      textCapitalization: widget.textCapitalization,
      enabled: widget.field.widget.enabled,
      textFieldKey: widget.textFieldKey,
      onChanged: (value) {
        widget.field.didChange(value);
        widget.onChanged?.call(value);
      },
      onSubmitted: widget.onSubmitted,
    );
  }
}

class CraftskyFormNumberField extends StatelessWidget {
  const new({
    required this.name,
    required this.label,
    super.key,
    this.controller,
    this.focusNode,
    this.initialValue,
    this.hintText,
    this.helperText,
    this.prefixText,
    this.suffixText,
    this.enabled = true,
    this.mode = CraftskyNumberInputMode.decimal,
    this.validator,
    this.onChanged,
    this.textFieldKey,
  }) : assert(
         controller == null || initialValue == null,
         'Provide either controller or initialValue, not both.',
       );

  final String name;
  final String label;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final num? initialValue;
  final String? hintText;
  final String? helperText;
  final String? prefixText;
  final String? suffixText;
  final bool enabled;
  final CraftskyNumberInputMode mode;
  final FormFieldValidator<num>? validator;
  final ValueChanged<num?>? onChanged;
  final Key? textFieldKey;

  @override
  Widget build(BuildContext context) {
    return FormBuilderField<num>(
      name: name,
      initialValue: initialValue ?? _parse(controller?.text),
      enabled: enabled,
      focusNode: focusNode,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: validator,
      builder: (field) {
        return _CraftskyFormNumberAdapter(
          field: field,
          label: label,
          controller: controller,
          focusNode: focusNode,
          hintText: hintText,
          helperText: helperText,
          prefixText: prefixText,
          suffixText: suffixText,
          textFieldKey: textFieldKey,
          mode: mode,
          onChanged: onChanged,
        );
      },
    );
  }

  num? _parse(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    return switch (mode) {
      CraftskyNumberInputMode.integer => int.tryParse(value.trim()),
      CraftskyNumberInputMode.decimal => num.tryParse(value.trim()),
    };
  }
}

class _CraftskyFormNumberAdapter extends StatefulWidget {
  const new({
    required this.field,
    required this.label,
    required this.controller,
    required this.focusNode,
    required this.hintText,
    required this.helperText,
    required this.prefixText,
    required this.suffixText,
    required this.textFieldKey,
    required this.mode,
    required this.onChanged,
  });

  final FormFieldState<num> field;
  final String label;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hintText;
  final String? helperText;
  final String? prefixText;
  final String? suffixText;
  final Key? textFieldKey;
  final CraftskyNumberInputMode mode;
  final ValueChanged<num?>? onChanged;

  @override
  State<_CraftskyFormNumberAdapter> createState() =>
      _CraftskyFormNumberAdapterState();
}

class _CraftskyFormNumberAdapterState
    extends State<_CraftskyFormNumberAdapter> {
  @override
  void didUpdateWidget(covariant _CraftskyFormNumberAdapter oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncControllerToFieldValue();
  }

  void _syncControllerToFieldValue() {
    final controller = widget.controller;
    if (controller == null) return;
    final value = _format(widget.field.value);
    if (controller.text == value) return;
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  String _format(num? value) => switch (value) {
    final int value => value.toString(),
    final num value => value.toString(),
    null => '',
  };

  @override
  Widget build(BuildContext context) {
    return CraftskyNumberInput(
      label: widget.label,
      controller: widget.controller,
      focusNode: widget.focusNode,
      initialValue: widget.controller == null ? widget.field.value : null,
      hintText: widget.hintText,
      helperText: widget.helperText,
      errorText: widget.field.errorText,
      prefixText: widget.prefixText,
      suffixText: widget.suffixText,
      textFieldKey: widget.textFieldKey,
      mode: widget.mode,
      enabled: widget.field.widget.enabled,
      onChanged: (value) {
        widget.field.didChange(value);
        widget.onChanged?.call(value);
      },
    );
  }
}

// Both Form and FormBuilder fields enforce the same record limits, after the
// field's specific constraints, and clear resolved errors during editing.
String? _validateText(
  BuildContext context,
  String? value,
  FormFieldValidator<String>? validator,
  int? maxLength,
  int? maxBytes,
) {
  final error = validator?.call(value);
  if (error != null) return error;
  final text = value ?? '';
  if ((maxLength != null && text.characters.length > maxLength) ||
      (maxBytes != null && utf8.encode(text).length > maxBytes)) {
    return AppLocalizations.of(context).textInputTooLong;
  }
  return null;
}
