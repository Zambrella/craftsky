import 'package:craftsky_app/shared/text/record_text_limits.dart';
import 'package:craftsky_app/theme/craftsky_field_scaffold.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A text field dressed in the CraftSky paper-cutout style: heavy label
/// above the field, chunky ink-black outline, and a hard-offset shadow
/// that appears while the field is focused — "lifting" the field off the
/// page when the user is interacting with it. Helper / error text sits
/// below in muted ink.
///
/// The surrounding [InputDecorationTheme] (set in `AppTheme`) gives the
/// inner [TextField] its radius, border width, and fill — this widget
/// adds the shadow and positions the label and helper outside the
/// decorated area.
class BrandTextField extends StatefulWidget {
  const new({
    required this.label,
    super.key,
    this.controller,
    this.initialValue,
    this.focusNode,
    this.hintText,
    this.helperText,
    this.errorText,
    this.counterText,
    this.labelLeading,
    this.labelTrailing,
    this.betweenLabelAndField,
    this.labelStyle,
    this.showLabel = true,
    this.helperStyle,
    this.helperAlignment = AlignmentDirectional.centerStart,
    this.textFieldKey,
    this.prefixIcon,
    this.prefixText,
    this.suffixIcon,
    this.suffixText,
    this.maxLength,
    this.maxBytes,
    this.maxLines = 1,
    this.minLines,
    this.obscureText = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.inputFormatters,
    this.autofillHints,
    this.onChanged,
    this.onSubmitted,
    this.enabled = true,
    this.required = false,
    this.requiredLabel = 'required',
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
  final String? counterText;
  final Widget? labelLeading;
  final Widget? labelTrailing;
  final Widget? betweenLabelAndField;
  final TextStyle? labelStyle;
  final bool showLabel;
  final TextStyle? helperStyle;
  final AlignmentGeometry helperAlignment;
  final Key? textFieldKey;
  final Widget? prefixIcon;
  final String? prefixText;
  final Widget? suffixIcon;
  final String? suffixText;
  final int? maxLength;
  final int? maxBytes;
  final int? maxLines;
  final int? minLines;
  final bool obscureText;
  final bool autocorrect;
  final bool enableSuggestions;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final List<TextInputFormatter>? inputFormatters;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool enabled;
  final bool required;
  final String requiredLabel;

  @override
  State<BrandTextField> createState() => _BrandTextFieldState();
}

class _BrandTextFieldState extends State<BrandTextField> {
  FocusNode? _internalFocusNode;
  FocusNode get _focusNode =>
      widget.focusNode ?? (_internalFocusNode ??= FocusNode());
  TextEditingController? _internalController;
  TextEditingController? get _controller =>
      widget.controller ??
      (_internalController ??= _createInternalController());

  bool _focused = false;
  late int _currentLength;

  TextEditingController _createInternalController() {
    return TextEditingController(text: widget.initialValue ?? '');
  }

  @override
  void initState() {
    super.initState();
    _currentLength = _controller?.text.characters.length ?? 0;
    _focused = _focusNode.hasFocus;
    _focusNode.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(covariant BrandTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _internalFocusNode)?.removeListener(
        _onFocusChange,
      );
      _focusNode.addListener(_onFocusChange);
      _focused = _focusNode.hasFocus;
    }
    if (widget.controller == null &&
        oldWidget.initialValue != widget.initialValue) {
      final controller = _controller;
      final nextText = widget.initialValue ?? '';
      if (controller != null && controller.text != nextText) {
        controller.value = TextEditingValue(
          text: nextText,
          selection: TextSelection.collapsed(offset: nextText.length),
        );
      }
    }
    _currentLength = _controller?.text.characters.length ?? 0;
  }

  void _onFocusChange() {
    final hasFocus = _focusNode.hasFocus;
    if (hasFocus != _focused) {
      setState(() => _focused = hasFocus);
    }
  }

  void _onChanged(String value) {
    if (widget.maxLength != null) {
      setState(() => _currentLength = value.characters.length);
    }
    widget.onChanged?.call(value);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _internalFocusNode?.dispose();
    _internalController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radii = theme.extension<RadiusTheme>()!;
    final colors = theme.colorScheme;
    final hasError = widget.errorText != null;

    return CraftskyFieldScaffold(
      label: widget.label,
      focusNode: _focusNode,
      helperText: widget.helperText,
      errorText: widget.errorText,
      counterText:
          widget.counterText ??
          (widget.maxLength == null
              ? null
              : '$_currentLength/${widget.maxLength}'),
      labelLeading: widget.labelLeading,
      labelTrailing: widget.labelTrailing,
      betweenLabelAndChild: widget.betweenLabelAndField,
      labelStyle: widget.labelStyle,
      showLabel: widget.showLabel,
      helperStyle: widget.helperStyle,
      helperAlignment: widget.helperAlignment,
      enabled: widget.enabled,
      required: widget.required,
      requiredLabel: widget.requiredLabel,
      semanticHint: [widget.hintText, widget.counterText].nonNulls.join('. '),
      semanticValue: _controller?.text,
      textFieldSemantics: true,
      child: TextField(
        key: widget.textFieldKey,
        controller: _controller,
        focusNode: _focusNode,
        enabled: widget.enabled,
        maxLines: widget.maxLines,
        minLines: widget.minLines,
        maxLength: widget.maxLength,
        obscureText: widget.obscureText,
        autocorrect: widget.autocorrect,
        enableSuggestions: widget.enableSuggestions,
        keyboardType: widget.keyboardType,
        textInputAction: widget.textInputAction,
        textCapitalization: widget.textCapitalization,
        inputFormatters: [
          ...?widget.inputFormatters,
          if (widget.maxBytes case final maxBytes?)
            Utf8LengthLimitingTextInputFormatter(maxBytes),
          if (widget.maxLength case final maxLength?)
            LengthLimitingTextInputFormatter(maxLength),
        ],
        autofillHints: widget.autofillHints,
        onChanged: _onChanged,
        onSubmitted: widget.onSubmitted,
        style: theme.textTheme.bodyLarge,
        decoration: InputDecoration(
          // The label/helper/error are rendered outside this decoration
          // by the surrounding column — see above and below.
          hintText: widget.hintText,
          prefixIcon: widget.prefixIcon,
          prefixText: widget.prefixText,
          suffixIcon: widget.suffixIcon,
          suffixText: widget.suffixText,
          counterText: '',
          errorBorder: hasError
              ? OutlineInputBorder(
                  borderRadius: BorderRadius.circular(radii.r3),
                  borderSide: BorderSide(color: colors.error, width: 2),
                )
              : null,
          focusedErrorBorder: hasError
              ? OutlineInputBorder(
                  borderRadius: BorderRadius.circular(radii.r3),
                  borderSide: BorderSide(color: colors.error, width: 2),
                )
              : null,
        ),
      ),
    );
  }
}
