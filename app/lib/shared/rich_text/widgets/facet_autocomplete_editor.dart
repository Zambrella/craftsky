import 'dart:async';
import 'dart:math' as math;

import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/profile/models/profile_handle.dart';
import 'package:craftsky_app/profile/widgets/compact_profile_identity.dart';
import 'package:craftsky_app/profile/widgets/profile_avatar.dart';
import 'package:craftsky_app/projects/data/project_relationships_api.dart';
import 'package:craftsky_app/projects/models/project_named_links.dart';
import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:craftsky_app/projects/widgets/project_suggestion_tile.dart';
import 'package:craftsky_app/shared/messaging/context_messenger_extension.dart';
import 'package:craftsky_app/shared/rich_text/data/facet_suggestion_repository.dart';
import 'package:craftsky_app/shared/rich_text/facet_autocomplete_controller.dart';
import 'package:craftsky_app/shared/rich_text/facet_syntax.dart';
import 'package:craftsky_app/shared/rich_text/facet_token_parser.dart';
import 'package:craftsky_app/shared/rich_text/hashtag_budget.dart';
import 'package:craftsky_app/shared/rich_text/providers/facet_suggestion_providers.dart';
import 'package:craftsky_app/shared/text/record_text_limits.dart';
import 'package:craftsky_app/theme/brand_text_field.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Text controller that colors the active editable mention/hashtag token.
class FacetTextEditingController extends TextEditingController {
  /// Creates a facet-aware editing controller.
  new({super.text});

  List<ProjectNamedLink> _projectLinks = const [];
  VoidCallback? _showProjectSuggestions;

  List<ProjectNamedLink> get projectLinks => List.unmodifiable(_projectLinks);

  void hydrateProjectLinks(List<Map<String, dynamic>>? facets) {
    _projectLinks = namedProjectLinksFromFacets(text, facets);
  }

  void openProjectSuggestions() => _showProjectSuggestions?.call();

  void addProjectLink(ProjectNamedLink link) {
    _projectLinks = [
      for (final existing in _projectLinks)
        if (existing.end <= link.start || existing.start >= link.end) existing,
      link,
    ];
    notifyListeners();
  }

  void removeProjectLink(ProjectNamedLink link) {
    _projectLinks = _projectLinks.where((item) => item != link).toList();
    notifyListeners();
  }

  List<Map<String, dynamic>> projectFacetsFor(String submittedText) =>
      rawNamedProjectFacets(
        links: _projectLinks,
        text: submittedText,
        leadingTrim: submittedText == text.trim()
            ? text.length - text.trimLeft().length
            : 0,
      );

  @override
  set value(TextEditingValue next) {
    _projectLinks = rebaseProjectLinks(_projectLinks, value, next);
    super.value = next;
  }

  void replaceProjectText(TextRange range, String replacement) {
    final next = TextEditingValue(
      text: text.replaceRange(range.start, range.end, replacement),
      selection: TextSelection.collapsed(
        offset: range.start + replacement.length,
      ),
    );
    _projectLinks = rebaseProjectLinks(
      _projectLinks,
      value,
      next,
      replacedRange: range,
    );
    super.value = next;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    required bool withComposing,
    TextStyle? style,
  }) {
    final prefix =
        context.dependOnInheritedWidgetOfExactType<_HashtagPrefix>()?.tags ??
        const <String>[];
    final accepted = acceptedHashtags([
      ...prefix,
      ...hashtagsInText(value.text),
    ]);
    final ranges =
        _editableFacetTokenRanges(value.text)
            .where(
              (range) =>
                  !value.text
                      .substring(range.start, range.end)
                      .startsWith('#') ||
                  accepted.contains(
                    value.text
                        .substring(range.start + 1, range.end)
                        .toLowerCase(),
                  ),
            )
            .toList()
          ..addAll(
            _projectLinks.map(
              (link) =>
                  _EditableFacetTokenRange(start: link.start, end: link.end),
            ),
          )
          ..sort((left, right) => left.start.compareTo(right.start));
    if (ranges.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final text = value.text;
    final baseStyle = style ?? DefaultTextStyle.of(context).style;
    final facetStyle = baseStyle.copyWith(
      color: Theme.of(context).colorScheme.primary,
    );
    final children = <InlineSpan>[];
    var cursor = 0;
    for (final range in ranges) {
      if (range.start < cursor) continue;
      if (range.start > cursor) {
        children.add(TextSpan(text: text.substring(cursor, range.start)));
      }
      children.add(
        TextSpan(
          text: text.substring(range.start, range.end),
          style: facetStyle,
        ),
      );
      cursor = range.end;
    }
    if (cursor < text.length) {
      children.add(TextSpan(text: text.substring(cursor)));
    }

    return TextSpan(style: baseStyle, children: children);
  }
}

class _EditableFacetTokenRange {
  const new({required this.start, required this.end});

  final int start;
  final int end;
}

List<_EditableFacetTokenRange> _editableFacetTokenRanges(String text) {
  final ranges = <_EditableFacetTokenRange>[];
  var index = 0;
  while (index < text.length) {
    final trigger = text[index];
    if ((trigger == '@' || trigger == '#') &&
        hasFacetTokenBoundary(text, index)) {
      final end = _editableTokenEnd(text, index + 1, trigger);
      if (end > index + 1) {
        ranges.add(_EditableFacetTokenRange(start: index, end: end));
        index = end;
        continue;
      }
    }
    index++;
  }

  for (final match in facetLinkPattern.allMatches(text)) {
    final prefix = match.group(1) ?? '';
    final visibleLink = trimFacetLinkText(match.group(2)!);
    if (visibleLink.isEmpty) {
      continue;
    }
    final start = match.start + prefix.length;
    ranges.add(
      _EditableFacetTokenRange(start: start, end: start + visibleLink.length),
    );
  }

  ranges.sort((a, b) {
    final startComparison = a.start.compareTo(b.start);
    if (startComparison != 0) {
      return startComparison;
    }
    return b.end.compareTo(a.end);
  });

  final nonOverlappingRanges = <_EditableFacetTokenRange>[];
  var previousEnd = -1;
  for (final range in ranges) {
    if (range.start < previousEnd) {
      continue;
    }
    nonOverlappingRanges.add(range);
    previousEnd = range.end;
  }

  return nonOverlappingRanges;
}

int _editableTokenEnd(String text, int start, String trigger) {
  var index = start;
  while (index < text.length) {
    final iterator = text.substring(index).runes.iterator;
    if (!iterator.moveNext()) return index;
    final char = String.fromCharCode(iterator.current);
    final isValid = trigger == '@'
        ? isEditableMentionChar(char)
        : isEditableHashtagChar(char);
    if (!isValid) {
      return index;
    }
    index += char.length;
  }
  return index;
}

class _HashtagPrefix extends InheritedWidget {
  const new({required this.tags, required super.child});
  final List<String> tags;
  @override
  bool updateShouldNotify(_HashtagPrefix oldWidget) => true;
}

/// Reusable editor with mention/hashtag autocomplete support.
class FacetAutocompleteEditor extends ConsumerStatefulWidget {
  /// Creates an autocomplete editor around the app's branded text field.
  const new({
    required this.label,
    required this.controller,
    super.key,
    this.textFieldKey,
    this.focusNode,
    this.hintText,
    this.minLines,
    this.maxLines = 1,
    this.maxLength,
    this.maxBytes,
    this.enabled = true,
    this.errorText,
    this.helperText,
    this.counterText,
    this.betweenLabelAndField,
    this.helperAlignment = AlignmentDirectional.centerStart,
    this.suffixIcon,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.sentences,
    this.onSubmitted,
    this.onChanged,
    this.allowedTokenKinds,
    this.enableProjectLinks = false,
    this.precedingHashtags,
    this.required = false,
    this.requiredLabel = 'required',
  });

  /// Field label.
  final String label;

  /// Text controller owned by the parent surface.
  final FacetTextEditingController controller;

  /// Optional key for the inner text field.
  final Key? textFieldKey;

  /// Optional focus node owned by the parent surface.
  final FocusNode? focusNode;

  /// Placeholder text.
  final String? hintText;

  /// Minimum lines for multiline editors.
  final int? minLines;

  /// Maximum lines for multiline editors.
  final int? maxLines;

  final int? maxLength;
  final int? maxBytes;

  /// Whether the field is enabled.
  final bool enabled;

  /// Optional error text below the field.
  final String? errorText;

  /// Optional helper text below the field.
  final String? helperText;

  /// Optional display counter computed from the submitted text.
  final String? counterText;

  /// Optional content rendered between the label and the text field.
  final Widget? betweenLabelAndField;

  /// Alignment for helper text.
  final AlignmentGeometry helperAlignment;

  /// Optional trailing widget inside the field decoration.
  final Widget? suffixIcon;

  /// Keyboard type for the inner text field.
  final TextInputType? keyboardType;

  /// Text input action for the inner text field.
  final TextInputAction? textInputAction;

  /// Keyboard capitalization for prose or short names containing facets.
  final TextCapitalization textCapitalization;

  /// Parent submitted callback.
  final ValueChanged<String>? onSubmitted;

  /// Parent change callback.
  final ValueChanged<String>? onChanged;

  /// Autocomplete token kinds this editor should respond to.
  final Set<ActiveFacetTokenKind>? allowedTokenKinds;

  final bool enableProjectLinks;

  final List<String> Function()? precedingHashtags;

  /// Whether the label should display the required marker.
  final bool required;

  /// Required marker text rendered beside the label.
  final String requiredLabel;

  @override
  ConsumerState<FacetAutocompleteEditor> createState() =>
      _FacetAutocompleteEditorState();
}

class _FacetAutocompleteEditorState
    extends ConsumerState<FacetAutocompleteEditor>
    with WidgetsBindingObserver {
  static const _suggestionOverlayBaseWidth = 300.0;
  static const _maxDisplayedSuggestions = 5;

  FocusNode? _internalFocusNode;
  late FocusNode _focusNode;
  Timer? _debounceTimer;
  OverlayEntry? _suggestionOverlay;
  _SuggestionOverlayGeometry? _suggestionOverlayGeometry;
  ActiveFacetToken? _activeToken;
  List<AccountSuggestion>? _accountSuggestions;
  List<HashtagSuggestion>? _hashtagSuggestions;
  List<ProjectTarget>? _projectSuggestions;
  int _projectSelection = 0;
  bool _projectSuggestionsFailed = false;
  String? _projectSuggestionsCursor;
  Timer? _linkTimer;
  int _linkLookupRevision = 0;
  LinkFacetToken? _pastedLink;
  ProjectTarget? _pastedProject;
  final _dismissedLinks = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focusNode = widget.focusNode ?? (_internalFocusNode = FocusNode());
    _focusNode.addListener(_onFocusChanged);
    if (widget.enableProjectLinks) {
      widget.controller._showProjectSuggestions = _showProjectSuggestions;
    }
  }

  @override
  void didUpdateWidget(covariant FacetAutocompleteEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      _focusNode.removeListener(_onFocusChanged);
      _focusNode = widget.focusNode ?? (_internalFocusNode ??= FocusNode());
      _focusNode.addListener(_onFocusChanged);
    }
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller._showProjectSuggestions = null;
    }
    widget.controller._showProjectSuggestions = widget.enableProjectLinks
        ? _showProjectSuggestions
        : null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounceTimer?.cancel();
    _linkTimer?.cancel();
    widget.controller._showProjectSuggestions = null;
    _focusNode.removeListener(_onFocusChanged);
    _internalFocusNode?.dispose();
    _removeSuggestionOverlay();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    if (_hasSuggestionSurface) _updateSuggestionOverlay();
  }

  void _onFocusChanged() {
    if (_focusNode.hasFocus) {
      return;
    }
    _debounceTimer?.cancel();
    setState(() {
      _activeToken = null;
      _accountSuggestions = null;
      _hashtagSuggestions = null;
      _projectSuggestions = null;
    });
    _removeSuggestionOverlay();
  }

  Future<void> _onChanged(String text) async {
    widget.onChanged?.call(text);
    if (widget.enableProjectLinks) _checkForPastedProject(text);
    final token = FacetAutocompleteController.detectActiveToken(
      widget.controller.value,
      allowProjectLinks: widget.enableProjectLinks,
    );
    _debounceTimer?.cancel();
    if (token == null ||
        !(widget.allowedTokenKinds?.contains(token.kind) ?? true)) {
      setState(() {
        _activeToken = null;
        _accountSuggestions = null;
        _hashtagSuggestions = null;
      });
      _removeSuggestionOverlay();
      return;
    }

    setState(() {
      _activeToken = token;
      _accountSuggestions = null;
      _hashtagSuggestions = null;
      _projectSuggestions = null;
      _projectSuggestionsFailed = false;
    });
    _removeSuggestionOverlay();

    final debounce = ref.read(facetAutocompleteDebounceProvider);
    _debounceTimer = Timer(debounce, () async {
      if (token.kind == ActiveFacetTokenKind.mention) {
        final suggestions = await ref
            .read(accountSuggestionRepositoryProvider)
            .searchAccounts(token.query);
        if (!mounted || _activeToken != token) {
          return;
        }
        setState(() => _accountSuggestions = suggestions);
        _updateSuggestionOverlay();
      } else if (token.kind == ActiveFacetTokenKind.project) {
        await _loadProjectSuggestions(token);
      } else {
        final suggestions = await ref
            .read(hashtagSuggestionRepositoryProvider)
            .searchHashtags(token.query);
        if (!mounted || _activeToken != token) {
          return;
        }
        setState(() => _hashtagSuggestions = suggestions);
        _updateSuggestionOverlay();
      }
    });
  }

  Future<void> _loadProjectSuggestions(
    ActiveFacetToken token, {
    bool append = false,
  }) async {
    final api = ref.read(projectRelationshipsApiProvider);
    try {
      final page = await api.suggestions(
        token.query,
        cursor: append ? _projectSuggestionsCursor : null,
      );
      if (!mounted ||
          _activeToken != token ||
          (_focusNode.hasFocus &&
              widget.controller.selection.end != token.end) ||
          !identical(api, ref.read(projectRelationshipsApiProvider))) {
        return;
      }
      setState(() {
        if (!append) _projectSelection = 0;
        _projectSuggestions = [
          ...?(append ? _projectSuggestions : null),
          ...page.items,
        ];
        _projectSuggestionsCursor = page.cursor;
        _projectSuggestionsFailed = false;
      });
    } on Object {
      if (!mounted ||
          _activeToken != token ||
          !identical(api, ref.read(projectRelationshipsApiProvider))) {
        return;
      }
      setState(() {
        _projectSuggestions ??= const [];
        _projectSuggestionsFailed = true;
      });
    }
    _updateSuggestionOverlay();
  }

  void _showProjectSuggestions() {
    if (!widget.enabled || !widget.enableProjectLinks) return;
    final controller = widget.controller;
    final selection = controller.selection;
    final start = selection.isValid ? selection.start : controller.text.length;
    final end = selection.isValid ? selection.end : start;
    final trigger = start == 0 || controller.text[start - 1] == ' '
        ? '!'
        : ' !';
    final text = controller.text.replaceRange(start, end, trigger);
    if (!_acceptsReplacement(text)) return;
    controller.replaceProjectText(TextRange(start: start, end: end), trigger);
    _focusNode.requestFocus();
    unawaited(_onChanged(text));
  }

  void _checkForPastedProject(String text) {
    _linkTimer?.cancel();
    final revision = ++_linkLookupRevision;
    if (_pastedLink != null) {
      setState(() {
        _pastedLink = null;
        _pastedProject = null;
      });
    }
    final controller = widget.controller;
    final named = controller.projectLinks;
    final candidates = [
      for (final link in detectSupportedFacetTokens(
        text,
      ).whereType<LinkFacetToken>())
        if (!_dismissedLinks.contains(link.uri) &&
            !named.any(
              (item) => item.start < link.charEnd && item.end > link.charStart,
            ))
          if (projectPostAddressFromPermalink(link.uri) case final address?)
            (link: link, address: address),
    ];
    if (candidates.isEmpty) return;
    _linkTimer = Timer(const Duration(milliseconds: 350), () async {
      final api = ref.read(projectRelationshipsApiProvider);
      for (final candidate in candidates.reversed) {
        ProjectTarget? project;
        try {
          project = await api.linkTarget(candidate.address);
        } on Object {
          // Keep ordinary and unavailable URLs as authored.
        }
        if (!mounted ||
            revision != _linkLookupRevision ||
            !identical(widget.controller, controller) ||
            controller.text != text ||
            !identical(api, ref.read(projectRelationshipsApiProvider))) {
          return;
        }
        if (project == null) continue;
        setState(() {
          _pastedLink = candidate.link;
          _pastedProject = project;
        });
        break;
      }
    });
  }

  void _linkProject(
    ProjectTarget project,
    int start,
    int end, {
    String? exactUrl,
  }) {
    final controller = widget.controller;
    if (start < 0 || end > controller.text.length) return;
    final label = project.displayName.trim();
    if (label.isEmpty) return;
    final trailing =
        exactUrl != null ||
            (end < controller.text.length && controller.text[end] == ' ')
        ? ''
        : ' ';
    final text = controller.text.replaceRange(start, end, '$label$trailing');
    if (!_acceptsReplacement(text)) return;
    controller
      ..replaceProjectText(
        TextRange(start: start, end: end),
        '$label$trailing',
      )
      ..addProjectLink((
        start: start,
        end: start + label.length,
        url: exactUrl ?? projectPostPermalink(project.post),
      ));
    widget.onChanged?.call(text);
    _focusNode.requestFocus();
    setState(() {
      _activeToken = null;
      _projectSuggestions = null;
      _pastedProject = null;
      _pastedLink = null;
    });
    _removeSuggestionOverlay();
    _checkForPastedProject(text);
  }

  Future<void> _selectProject(ProjectTarget project) async {
    final token = _activeToken;
    final controller = widget.controller;
    if (token == null ||
        token.kind != ActiveFacetTokenKind.project ||
        controller.selection.end != token.end) {
      return;
    }
    final value = controller.value;
    final api = ref.read(projectRelationshipsApiProvider);
    final urls = {
      ...controller.projectLinks.map((link) => link.url),
      for (final link in detectSupportedFacetTokens(
        value.text,
      ).whereType<LinkFacetToken>())
        link.uri,
    };
    final addresses = {
      for (final url in urls) ?projectPostAddressFromPermalink(url),
    };
    final makes = await api.resolveLinkedMakes(addresses);
    if (!mounted ||
        _activeToken != token ||
        !identical(controller, widget.controller) ||
        controller.value != value ||
        !identical(api, ref.read(projectRelationshipsApiProvider))) {
      return;
    }
    final l10n = AppLocalizations.of(context);
    if (makes.contains(project.makeUri) || addresses.contains(project.post)) {
      context.showInfo(l10n.projectAlreadyLinked);
      return;
    }
    if (makes.length >= maxLinkedProjects) {
      context.showError(l10n.projectLinkLimit);
      return;
    }
    _linkProject(project, token.start, token.end);
  }

  KeyEventResult _projectKeys(FocusNode node, KeyEvent event) {
    if (_activeToken?.kind != ActiveFacetTokenKind.project ||
        event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final suggestions = _projectSuggestions;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      setState(() => _activeToken = null);
      _removeSuggestionOverlay();
      return KeyEventResult.handled;
    }
    if (suggestions == null || suggestions.isEmpty) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
        event.logicalKey == LogicalKeyboardKey.arrowUp) {
      final delta = event.logicalKey == LogicalKeyboardKey.arrowDown ? 1 : -1;
      setState(
        () => _projectSelection = (_projectSelection + delta).clamp(
          0,
          suggestions.length - 1,
        ),
      );
      _updateSuggestionOverlay();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter) {
      unawaited(_selectProject(suggestions[_projectSelection]));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool _acceptsReplacement(String text) =>
      (widget.maxLength == null ||
          text.characters.length <= widget.maxLength!) &&
      (widget.maxBytes == null ||
          RecordTextLimit(
            text.characters.length,
            widget.maxBytes!,
          ).accepts(text));

  void _selectMention(AccountSuggestion account) {
    final token = _activeToken;
    final alias = ProfileHandle(account.handle).aliasInput;
    if (token == null || alias == null) {
      return;
    }
    final replacement = FacetAutocompleteController.replaceActiveToken(
      current: widget.controller.value,
      token: token,
      replacementWithSingleTrailingSpace: '@$alias ',
    );
    if (!_acceptsReplacement(replacement.text)) return;
    widget.controller.value = replacement;
    widget.onChanged?.call(widget.controller.text);
    _focusNode.requestFocus();
    setState(() {
      _activeToken = null;
      _accountSuggestions = null;
      _hashtagSuggestions = null;
    });
    _removeSuggestionOverlay();
  }

  void _selectHashtag(HashtagSuggestion hashtag) {
    final token = _activeToken;
    if (token == null) {
      return;
    }
    final replacement = FacetAutocompleteController.replaceActiveToken(
      current: widget.controller.value,
      token: token,
      replacementWithSingleTrailingSpace: '#${hashtag.tag} ',
    );
    if (!_acceptsReplacement(replacement.text)) return;
    widget.controller.value = replacement;
    widget.onChanged?.call(widget.controller.text);
    _focusNode.requestFocus();
    setState(() {
      _activeToken = null;
      _accountSuggestions = null;
      _hashtagSuggestions = null;
    });
    _removeSuggestionOverlay();
  }

  bool get _hasSuggestionSurface {
    return switch (_activeToken?.kind) {
      ActiveFacetTokenKind.mention => _accountSuggestions != null,
      ActiveFacetTokenKind.hashtag =>
        _hashtagSuggestions != null && _hashtagSuggestions!.isNotEmpty,
      ActiveFacetTokenKind.project => _projectSuggestions != null,
      null => false,
    };
  }

  void _updateSuggestionOverlay() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_hasSuggestionSurface) {
        _removeSuggestionOverlay();
        return;
      }

      final geometry = _computeSuggestionOverlayGeometry();
      if (geometry == null) {
        _removeSuggestionOverlay();
        return;
      }

      _suggestionOverlayGeometry = geometry;
      final overlay = Overlay.of(context);
      if (_suggestionOverlay == null) {
        _suggestionOverlay = OverlayEntry(
          builder: (_) => _SuggestionOverlay(
            geometry: _suggestionOverlayGeometry!,
            child: _buildSuggestionList(),
          ),
        );
        overlay.insert(_suggestionOverlay!);
      } else {
        _suggestionOverlay!.markNeedsBuild();
      }
    });
  }

  void _removeSuggestionOverlay() {
    _suggestionOverlay?.remove();
    _suggestionOverlay = null;
    _suggestionOverlayGeometry = null;
  }

  _SuggestionOverlayGeometry? _computeSuggestionOverlayGeometry() {
    final token = _activeToken;
    final textFieldContext = _focusNode.context;
    final overlayBox = Overlay.of(context).context.findRenderObject();
    final textFieldBox = textFieldContext?.findRenderObject();
    if (token == null ||
        overlayBox is! RenderBox ||
        textFieldBox is! RenderBox) {
      return null;
    }

    final renderEditable = _findRenderEditable(textFieldBox);
    if (renderEditable == null) {
      return null;
    }

    final caretRect = renderEditable.getLocalRectForCaret(
      TextPosition(offset: token.start),
    );
    final tokenStart = overlayBox.globalToLocal(
      renderEditable.localToGlobal(caretRect.bottomLeft),
    );
    final overlayWidth = overlayBox.size.width;
    const viewportPadding = 8.0;
    final availableWidth = math.max<double>(
      0,
      overlayWidth - (viewportPadding * 2),
    );
    final width = math.min(
      MediaQuery.textScalerOf(context).scale(_suggestionOverlayBaseWidth),
      availableWidth,
    );
    final maxLeft = overlayWidth - viewportPadding - width;
    final left = tokenStart.dx
        .clamp(math.min(viewportPadding, maxLeft), maxLeft)
        .toDouble();

    // Read the view itself: sheets and scaffolds may remove viewInsets from
    // their descendant MediaQuery even though this overlay spans the keyboard.
    final view = View.of(context);
    final viewData = MediaQueryData.fromView(view);
    final visibleTop = overlayBox
        .globalToLocal(
          Offset(0, viewData.padding.top),
        )
        .dy;
    final visibleBottom = overlayBox
        .globalToLocal(
          Offset(
            0,
            viewData.size.height -
                math.max(
                  viewData.viewInsets.bottom,
                  viewData.padding.bottom,
                ),
          ),
        )
        .dy;
    final top = math.max(0, visibleTop) + viewportPadding;
    final bottom =
        math.min(overlayBox.size.height, visibleBottom) - viewportPadding;
    final caretTop = overlayBox
        .globalToLocal(
          renderEditable.localToGlobal(caretRect.topLeft),
        )
        .dy;
    final above = (caretTop - viewportPadding)
        .clamp(top, math.max(top, bottom))
        .toDouble();
    final below = (tokenStart.dy + viewportPadding)
        .clamp(top, math.max(top, bottom))
        .toDouble();
    if (bottom <= top) return null;

    return _SuggestionOverlayGeometry(
      left: left,
      width: width,
      top: top,
      bottom: bottom,
      above: above,
      below: below,
    );
  }

  Widget _buildSuggestionList() {
    return switch (_activeToken?.kind) {
      ActiveFacetTokenKind.mention => _MentionSuggestionList(
        suggestions: (_accountSuggestions ?? const [])
            .take(_maxDisplayedSuggestions)
            .toList(),
        onSelected: _selectMention,
      ),
      ActiveFacetTokenKind.hashtag => _HashtagSuggestionList(
        suggestions: (_hashtagSuggestions ?? const [])
            .take(_maxDisplayedSuggestions)
            .toList(),
        onSelected: _selectHashtag,
      ),
      ActiveFacetTokenKind.project => _buildProjectSuggestions(),
      null => const SizedBox.shrink(),
    };
  }

  Widget _buildProjectSuggestions() {
    final l10n = AppLocalizations.of(context);
    final suggestions = _projectSuggestions ?? const <ProjectTarget>[];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, project) in suggestions.indexed)
          ProjectSuggestionTile(
            project: project,
            selected: index == _projectSelection,
            onTap: () => _selectProject(project),
          ),
        if (_projectSuggestionsFailed)
          ListTile(
            title: Text(l10n.projectSearchFailed),
            trailing: TextButton(
              onPressed: () => _loadProjectSuggestions(_activeToken!),
              child: Text(l10n.retryButton),
            ),
          )
        else if (suggestions.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(l10n.projectSearchEmpty),
          )
        else if (_projectSuggestionsCursor != null)
          TextButton(
            onPressed: () =>
                _loadProjectSuggestions(_activeToken!, append: true),
            child: Text(l10n.projectLoadMore),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_hasSuggestionSurface) _updateSuggestionOverlay();
    return _HashtagPrefix(
      tags: widget.precedingHashtags?.call() ?? const [],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Focus(
            canRequestFocus: false,
            onKeyEvent: _projectKeys,
            child: BrandTextField(
              label: widget.label,
              textFieldKey: widget.textFieldKey,
              controller: widget.controller,
              focusNode: _focusNode,
              hintText: widget.hintText,
              minLines: widget.minLines,
              maxLines: widget.maxLines,
              maxLength: widget.maxLength,
              maxBytes: widget.maxBytes,
              enabled: widget.enabled,
              errorText: widget.errorText,
              helperText: widget.helperText,
              counterText: widget.counterText,
              betweenLabelAndField: widget.betweenLabelAndField,
              helperAlignment: widget.helperAlignment,
              suffixIcon: widget.suffixIcon,
              required: widget.required,
              requiredLabel: widget.requiredLabel,
              keyboardType: widget.keyboardType,
              textInputAction: widget.textInputAction,
              textCapitalization: widget.textCapitalization,
              onSubmitted: widget.onSubmitted,
              onChanged: _onChanged,
            ),
          ),
          if (widget.enableProjectLinks &&
              _pastedProject != null &&
              _pastedLink != null)
            Row(
              children: [
                TextButton(
                  onPressed: widget.enabled
                      ? () {
                          final link = _pastedLink!;
                          _linkProject(
                            _pastedProject!,
                            link.charStart,
                            link.charEnd,
                            exactUrl: link.uri,
                          );
                        }
                      : null,
                  child: Text(AppLocalizations.of(context).projectLinkLabel),
                ),
                TextButton(
                  onPressed: widget.enabled
                      ? () {
                          _dismissedLinks.add(_pastedLink!.uri);
                          _checkForPastedProject(widget.controller.text);
                        }
                      : null,
                  child: Text(AppLocalizations.of(context).dialogCancelDefault),
                ),
              ],
            ),
          if (widget.enableProjectLinks &&
              widget.controller.projectLinks.isNotEmpty)
            Wrap(
              spacing: 4,
              children: [
                for (final link in widget.controller.projectLinks)
                  InputChip(
                    label: Text(
                      widget.controller.text.substring(link.start, link.end),
                    ),
                    onDeleted: widget.enabled
                        ? () {
                            setState(
                              () => widget.controller.removeProjectLink(link),
                            );
                            widget.onChanged?.call(widget.controller.text);
                          }
                        : null,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

RenderEditable? _findRenderEditable(RenderObject root) {
  if (root is RenderEditable) {
    return root;
  }
  RenderEditable? match;
  root.visitChildren((child) {
    match ??= _findRenderEditable(child);
  });
  return match;
}

class _SuggestionOverlayGeometry {
  const new({
    required this.left,
    required this.width,
    required this.top,
    required this.bottom,
    required this.above,
    required this.below,
  });

  final double left;
  final double width;
  final double top;
  final double bottom;
  final double above;
  final double below;

  double get spaceAbove => above - top;
  double get spaceBelow => bottom - below;
}

class _SuggestionOverlay extends StatelessWidget {
  const new({required this.geometry, required this.child});

  final _SuggestionOverlayGeometry geometry;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: CustomSingleChildLayout(
        delegate: _SuggestionOverlayLayout(geometry),
        child: SingleChildScrollView(
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: child,
          ),
        ),
      ),
    );
  }
}

class _SuggestionOverlayLayout extends SingleChildLayoutDelegate {
  const new(this.geometry);

  final _SuggestionOverlayGeometry geometry;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints(
      minWidth: geometry.width,
      maxWidth: geometry.width,
      maxHeight: math.max(geometry.spaceAbove, geometry.spaceBelow),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    // Prefer below when the actual list fits; otherwise use the larger side.
    final below =
        childSize.height <= geometry.spaceBelow ||
        geometry.spaceBelow >= geometry.spaceAbove;
    return Offset(
      geometry.left,
      below ? geometry.below : geometry.above - childSize.height,
    );
  }

  @override
  bool shouldRelayout(_SuggestionOverlayLayout oldDelegate) =>
      geometry != oldDelegate.geometry;
}

class _MentionSuggestionList extends StatelessWidget {
  const new({
    required this.suggestions,
    required this.onSelected,
  });

  final List<AccountSuggestion> suggestions;
  final ValueChanged<AccountSuggestion> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unavailableHandleLabel =
        Localizations.of<AppLocalizations>(
          context,
          AppLocalizations,
        )?.handleUnavailable ??
        'Handle unavailable';
    if (suggestions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text('No results', style: theme.textTheme.bodyMedium),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final suggestion in suggestions)
          InkWell(
            onTap: ProfileHandle(suggestion.handle).isAliasEligible
                ? () => onSelected(suggestion)
                : null,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Semantics(
                    label: _avatarLabel(suggestion, unavailableHandleLabel),
                    container: true,
                    child: ExcludeSemantics(
                      child: ProfileAvatar(
                        avatarUrl: suggestion.avatar,
                        size: ProfileAvatarSize.small,
                        seed: ProfileHandle(suggestion.handle).displayLabel(
                          displayName: suggestion.displayName,
                          unavailableLabel: unavailableHandleLabel,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: CompactProfileIdentity(
                      handle: suggestion.handle,
                      displayName: suggestion.displayName,
                      crafts: suggestion.crafts,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  String _avatarLabel(
    AccountSuggestion suggestion,
    String unavailableHandleLabel,
  ) {
    final label = ProfileHandle(suggestion.handle).displayLabel(
      displayName: suggestion.displayName,
      unavailableLabel: unavailableHandleLabel,
    );
    return 'Avatar for $label';
  }
}

class _HashtagSuggestionList extends StatelessWidget {
  const new({
    required this.suggestions,
    required this.onSelected,
  });

  final List<HashtagSuggestion> suggestions;
  final ValueChanged<HashtagSuggestion> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final popularityStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final suggestion in suggestions)
          InkWell(
            onTap: () => onSelected(suggestion),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(child: Text('#${suggestion.tag}')),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CraftskyIcons.trending,
                        size: 16,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${suggestion.postCount} posts',
                        style: popularityStyle,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
