import 'dart:async';
import 'dart:convert';

import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/widgets/post_card.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/moderation/widgets/report_flow.dart';
import 'package:craftsky_app/projects/options/project_detail_filters.dart';
import 'package:craftsky_app/projects/options/project_option.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:craftsky_app/projects/widgets/project_card.dart'
    show CraftBadges;
import 'package:craftsky_app/projects/widgets/project_item_select_options.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/search/models/recent_search.dart';
import 'package:craftsky_app/search/providers/recent_searches_provider.dart';
import 'package:craftsky_app/search/providers/search_repository_provider.dart';
import 'package:craftsky_app/shared/browsing/browsing_context.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/browsing/guest_frame.dart';
import 'package:craftsky_app/shared/messaging/context_messenger_extension.dart';
import 'package:craftsky_app/shared/widgets/craftsky_empty_state.dart';
import 'package:craftsky_app/shared/widgets/craftsky_skeleton.dart';
import 'package:craftsky_app/shared/widgets/sort_menu_button.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/craftsky_field_scaffold.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/craftsky_select_inputs.dart';
import 'package:craftsky_app/theme/craftsky_text_inputs.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

typedef _Criteria = Map<String, dynamic>;
const _fields = [
  'keywords',
  'hashtags',
  'excludedKeywords',
  'excludedHashtags',
];
const Map<String, ({String label, String tags})> _termInputs = {
  'keywords': (label: 'Keywords and hashtags', tags: 'hashtags'),
  'excludedKeywords': (
    label: 'Exclude keywords and hashtags',
    tags: 'excludedHashtags',
  ),
};

String _matchMode(_Criteria a) {
  if (_values(a, 'keywords').isEmpty && _values(a, 'hashtags').isNotEmpty) {
    return a['hashtagMode'] == 'all' ? 'all' : 'any';
  }
  return a['keywordMode'] == 'any' ? 'any' : 'all';
}

const _shared = {'status', 'patternDifficulty', 'selfDrafted'};
const _choices = {
  'postType': {
    '': 'All posts',
    'regular': 'Regular posts',
    'projects': 'Projects',
  },
  'author': {
    '': 'Everyone',
    'following': 'People I follow (including me)',
    'me': 'My posts',
  },
  'date': {
    '': 'Any time',
    'last24Hours': 'Last 24 hours',
    'last7Days': 'Last 7 days',
    'last30Days': 'Last 30 days',
    'last3Months': 'Last 3 months',
    'lastYear': 'Last year',
    'custom': 'Custom range',
  },
  'media': {
    '': 'Any',
    'either': 'Has images or video',
    'images': 'Has images',
    'video': 'Has video',
    'text': 'Text only',
  },
  'sort': {
    '': 'Latest',
    'oldest': 'Oldest',
    'popular': 'Most popular',
    'relevant': 'Most relevant',
  },
};

_Criteria _decodeCriteria(String raw) {
  final a = jsonDecode(raw) as _Criteria;
  final options = <String, Set<String>>{
    for (final e in _choices.entries)
      e.key: {...e.value.keys, if (e.key == 'sort') 'chronological'},
    for (final k in ['keywordMode', 'hashtagMode']) k: {'', 'any', 'all'},
  };
  final lists = {..._fields, 'crafts'};
  final allowed = {
    'v',
    ...options.keys,
    ...lists,
    'projectFilters',
    'from',
    'to',
  };
  final details = a['projectFilters'] as _Criteria? ?? {};
  bool invalidList(Object? v) => v is! List || v.any((x) => x is! String);
  // JSON decoding keeps only the last occurrence of duplicate keys.
  final count = RegExp(r'"(?:[^"\\]|\\.)*"\s*:').allMatches(raw).length;
  if (a['v'] != 1 ||
      count != a.length + details.length ||
      a.keys.any(
        (k) =>
            !allowed.contains(k) ||
            a[k] == null ||
            (options.containsKey(k) && !options[k]!.contains(a[k])) ||
            (lists.contains(k) && invalidList(a[k])) ||
            ((k == 'from' || k == 'to') && a[k] is! String),
      ) ||
      details.values.any(invalidList)) {
    throw const FormatException();
  }
  // AppView treats an empty match mode as the omitted default.
  for (final key in ['keywordMode', 'hashtagMode']) {
    if (a[key] == '') a.remove(key);
  }
  _validateDefinition(a, details);
  return a;
}

bool _calendarDate(String value) {
  final day = DateTime.tryParse('${value}T00:00:00Z');
  return day != null && day.toIso8601String().split('T').first == value;
}

// Validate the entire definition before a guest is asked to sign in.
void _validateDefinition(_Criteria a, _Criteria details) {
  if (a['sort'] == 'relevant' && _values(a, 'keywords').isEmpty) {
    throw const FormatException();
  }
  final from = a['from'] as String? ?? '';
  final to = a['to'] as String? ?? '';
  if (a['date'] == 'custom'
      ? (!_calendarDate(from) || !_calendarDate(to) || from.compareTo(to) > 0)
      : (from.isNotEmpty || to.isNotEmpty)) {
    throw const FormatException();
  }
  var length = 0;
  for (final key in _fields) {
    final list = _values(a, key);
    if (list.length > 10) {
      throw const FormatException();
    }
    for (final raw in list) {
      final value = raw.trim();
      if (value.isEmpty || value.contains(RegExp(r'[\r\n]'))) {
        throw const FormatException();
      }
      if (key == 'hashtags' || key == 'excludedHashtags') {
        final tag = value.replaceFirst(RegExp('^#'), '').trim();
        if (tag.isEmpty ||
            tag.runes.length > 128 ||
            tag.contains(RegExp(r'[#/\s\x00-\x1f\x7f-\x9f]'))) {
          throw const FormatException();
        }
      } else {
        length += value.runes.length;
        if (length > 256 ||
            (value.contains('"') &&
                (!RegExp(r'^"[^"]+"$').hasMatch(value) ||
                    value.substring(1, value.length - 1).trim().isEmpty))) {
          throw const FormatException();
        }
      }
    }
  }
  final crafts = <String>{};
  for (final id in _values(a, 'crafts')) {
    final key = id.trim().toLowerCase();
    final craft = ProjectOptionCatalogs.craftTypes
        .where(
          (c) =>
              c.value.toLowerCase() == key ||
              c.value.split('#').last.toLowerCase() == key ||
              ProjectOptionCatalogs.profileIdForCraftToken(c.value) == key,
        )
        .firstOrNull;
    if (craft == null) {
      throw const FormatException();
    }
    crafts.add(craft.value);
  }
  if (crafts.isNotEmpty) {
    a['crafts'] = crafts.toList();
  }
  if (crafts.isEmpty &&
      !_fields.any((k) => _values(a, k).isNotEmpty) &&
      ![
        'postType',
        'media',
        'author',
        'date',
      ].any((k) => (a[k] as String? ?? '').isNotEmpty)) {
    throw const FormatException();
  }
  if (details.isEmpty) {
    return;
  }
  if (a['postType'] != 'projects') {
    throw const FormatException();
  }
  final craft = crafts.singleOrNull;
  final allowed = <String, Iterable<String>>{
    'status': ProjectOptionCatalogs.statuses.map((e) => e.value),
    'patternDifficulty': ProjectOptionCatalogs.patternDifficulties.map(
      (e) => e.value,
    ),
    'selfDrafted': const ['true'],
    if (craft != null) ...{
      'projectItem': projectItemSelectOptions(craft).map((e) => e.value),
      for (final d in ProjectDetailFilters.forCraft(craft))
        d.family.name: d.allOptionsFor(craft).map((e) => e.value),
    },
  };
  var count = 0;
  for (final key in details.keys) {
    final values = _values(details, key);
    count += values.length;
    final choices = allowed[key];
    if (choices == null ||
        values.isEmpty ||
        values.length > 10 ||
        count > 50 ||
        (key == 'selfDrafted' && values.length != 1) ||
        !values.every(choices.contains)) {
      throw const FormatException();
    }
  }
}

String _encode(_Criteria a) =>
    base64Url.encode(utf8.encode(jsonEncode(a))).replaceAll('=', '');
List<String> _values(_Criteria a, String key) =>
    (a[key] as List? ?? const []).cast<String>();
String _termLabel(String key, String value) {
  final prefix = key.startsWith('excluded') ? 'Exclude ' : '';
  final symbol = key.toLowerCase().contains('hashtag') ? '#' : '';
  return '$prefix$symbol$value';
}

List<String> _summaryParts(_Criteria a, {bool includeSort = false}) {
  final filters = a['projectFilters'] as _Criteria? ?? {};
  return [
    for (final v in _values(a, 'crafts'))
      ProjectOptionCatalogs.projectValueLabel(v),
    if (_values(a, 'keywords').length + _values(a, 'hashtags').length > 1)
      if (_matchMode(a) == 'any') 'Any term' else 'All terms',
    for (final key in _fields)
      for (final v in _values(a, key)) _termLabel(key, v),
    for (final k in filters.keys)
      for (final v in _values(filters, k))
        if (k == 'selfDrafted')
          'Self drafted'
        else
          ProjectOptionCatalogs.projectValueLabel(v),
    for (final k in _choices.keys.where((k) => includeSort || k != 'sort'))
      if (a[k] == 'custom')
        "${a['from']} – ${a['to']}"
      else if (a[k] != null && a[k] != '')
        _choices[k]![a[k]] ?? '',
  ];
}

class AdvancedSearchPage extends ConsumerWidget {
  const new({super.key, this.criteria, this.craft, this.words});
  final String? criteria;
  final String? craft;
  final String? words;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audience = ref.watch(browsingContextProvider);
    if (audience is BrowsingLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final policy = audience is MemberBrowsingContext
        ? ref.watch(activeContentLanguagePolicyProvider)
        : null;
    return _Builder(
      key: ValueKey((audience, policy, criteria, craft, words)),
      page: this,
      audience: audience,
    );
  }
}

class _Builder extends ConsumerStatefulWidget {
  const new({required super.key, required this.page, required this.audience});
  final AdvancedSearchPage page;
  final BrowsingContext audience;
  @override
  ConsumerState<_Builder> createState() => _BuilderState();
}

class _BuilderState extends ConsumerState<_Builder> {
  final Map<String, TextEditingController> inputs = {
    for (final key in _termInputs.keys) key: TextEditingController(),
  };
  final scroll = ScrollController();
  _Criteria draft = {'v': 1};
  _Criteria? applied;
  List<Post>? posts;
  String? cursor;
  String? notice;
  bool editing = true;
  bool expanded = false;
  Map<String, String> submittedText = {};
  final editorScroll = ScrollController();
  bool busy = false;
  bool get guest => widget.audience is GuestBrowsingContext;
  bool get current =>
      mounted && ref.read(browsingContextProvider) == widget.audience;
  _Criteria get filters => draft['projectFilters'] as _Criteria? ?? {};
  List<String> get crafts => _values(draft, 'crafts');
  String? get craft => crafts.length == 1 ? crafts.first : null;
  DateTime? rangeDate(String key) =>
      DateTime.tryParse(draft[key] as String? ?? '');
  bool get enabled {
    if (draft['date'] == 'custom') {
      final from = rangeDate('from');
      final to = rangeDate('to');
      return from != null && to != null && !to.isBefore(from);
    }
    return inputs.values.any((c) => c.text.trim().isNotEmpty) ||
        crafts.isNotEmpty ||
        [
          'date',
          'media',
          'author',
          'postType',
        ].any((k) => draft[k] != null && draft[k] != '');
  }

  @override
  void initState() {
    super.initState();
    final page = widget.page;
    final token = page.criteria;
    if (token != null) {
      try {
        if (!RegExp(r'^[A-Za-z0-9_-]{1,2000}$').hasMatch(token)) {
          throw const FormatException();
        }
        final a = _decodeCriteria(
          utf8.decode(base64Url.decode(base64Url.normalize(token))),
        );
        // Build the results route on the first frame so the filters don't
        // animate out while the outer search route is still sliding in.
        unawaited(run(a, original: token));
      } on Object {
        notice =
            'This search link is invalid. Clear the filters to start again.';
      }
    } else if (page.craft != null) {
      draft = {
        'v': 1,
        'crafts': [page.craft],
        'postType': 'projects',
      };
    } else {
      inputs['keywords']!.text = page.words ?? '';
    }
  }

  @override
  void dispose() {
    for (final c in inputs.values) {
      c.dispose();
    }
    editorScroll.dispose();
    scroll.dispose();
    super.dispose();
  }

  int resetCount = 0;

  void clearFilters() {
    setState(() {
      resetCount++;
      restore({'v': 1});
      applied = null;
      posts = null;
      cursor = null;
      notice = null;
      editing = true;
    });
    editorScroll.jumpTo(0);
    final page = widget.page;
    if ((page.criteria != null || page.craft != null || page.words != null) &&
        GoRouter.maybeOf(context) != null) {
      const AdvancedSearchRoute().replace(context);
    }
  }

  void restore(_Criteria a) {
    draft = jsonDecode(jsonEncode(a)) as _Criteria;
    if (draft['sort'] == 'chronological') draft.remove('sort');
    draft['keywordMode'] = _matchMode(a);
    for (final entry in _termInputs.entries) {
      inputs[entry.key]!.text = [
        ..._values(a, entry.key),
        for (final tag in _values(a, entry.value.tags))
          '#${tag.replaceFirst(RegExp('^#'), '')}',
      ].join(' ');
    }
  }

  List<String> draftTerms(String key) =>
      RegExp(r'"[^"]*(?:"|$)|[^\s,]+')
          .allMatches(inputs[key]!.text.replaceAll(RegExp('[“”]'), '"'))
          .map((m) => m[0]!)
          .toSet()
          .toList();

  String chipLabel(String term) =>
      term.length > 2 && term.startsWith('"') && term.endsWith('"')
      ? term.substring(1, term.length - 1)
      : term;

  bool get hasKeywords => draftTerms('keywords').any((v) => !v.startsWith('#'));

  void updateTerms() => setState(() {});

  _Criteria snapshot() {
    final a = {...draft};
    _fields.forEach(a.remove);
    for (final entry in _termInputs.entries) {
      final words = <String>{};
      final tags = <String>{};
      for (final term in draftTerms(entry.key)) {
        if (term.startsWith('#')) {
          tags.add(term.substring(1).toLowerCase());
        } else {
          words.add(term);
        }
      }
      // AppView recognises multi-word synonyms in the submitted order.
      if (words.isNotEmpty) {
        final terms = words.toList();
        if (entry.key == 'excludedKeywords') terms.sort();
        a[entry.key] = terms;
      }
      if (tags.isNotEmpty) a[entry.value.tags] = tags.toList()..sort();
    }
    final any = draft['keywordMode'] == 'any';
    if (a['hashtags'] != null) {
      a['hashtagMode'] = any ? 'any' : 'all';
    } else {
      a.remove('hashtagMode');
    }
    if (!any || !hasKeywords) a.remove('keywordMode');
    if (hasKeywords &&
        a['sort'] == null &&
        (applied == null || _values(applied!, 'keywords').isEmpty)) {
      a['sort'] = 'relevant';
    }
    if (!hasKeywords && a['sort'] == 'relevant') a.remove('sort');
    if (filters.isEmpty) a.remove('projectFilters');
    if (crafts.isEmpty) a.remove('crafts');
    a.removeWhere((_, v) => v == '');
    return a;
  }

  Future<void> run(
    _Criteria a, {
    String? original,
    bool more = false,
    bool sorting = false,
  }) async {
    if (guest && a['author'] != null && a['author'] != '') {
      setState(() => notice = 'Sign in to run this personal search.');
      // A personal search link can reach here during initState.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (current) unawaited(showGuestSignIn(context, ref));
      });
      return;
    }
    try {
      final params = {
        'criteria': original ?? _encode(a),
        'limit': '20',
        if (more) 'cursor': cursor!,
      };
      if (a['date'] == 'custom') {
        final from = DateTime.parse(a['from'] as String);
        final to = DateTime.parse(a['to'] as String);
        if (to.isBefore(from)) throw const FormatException();
        params['fromInstant'] = from.toUtc().toIso8601String();
        params['untilInstant'] = DateTime(
          to.year,
          to.month,
          to.day + 1,
        ).toUtc().toIso8601String();
      }
      if (params['criteria']!.length > 2000) {
        setState(
          () => notice = 'This search is too long. Remove a few filters.',
        );
        return;
      }
      setState(() {
        busy = true;
        notice = null;
        if (!more) {
          applied = a;
          posts = null;
          cursor = null;
          if (original != null) restore(a);
          if (!sorting) {
            expanded = false;
            submittedText = inputs.map(
              (key, controller) => MapEntry(key, controller.text),
            );
          }
          editing = false;
        }
      });
      if (!more && scroll.hasClients && scroll.position.hasContentDimensions) {
        scroll.jumpTo(0);
      }
      final result = await ref
          .read(searchRepositoryProvider)
          .searchAdvanced(params);
      if (!current) return;
      setState(() {
        posts = [...?posts, ...result.items];
        cursor = result.cursor;
      });
      if (!more && !guest && original == null) {
        final label = String.fromCharCodes(
          _summaryParts(a, includeSort: true).join(' · ').runes.take(120),
        );
        unawaited(
          ref
              .read(saveRecentSearchProvider.notifier)
              .save(
                SaveRecentSearchRequest(
                  type: RecentSearchType.advanced,
                  displayLabel: label,
                  payload: AdvancedRecentSearchPayload(a),
                ),
              ),
        );
      }
    } on Object {
      if (current) {
        setState(
          () => notice = 'Check the filters and try again.',
        );
      }
    } finally {
      if (current) setState(() => busy = false);
    }
  }

  Future<void> copy() async {
    try {
      await Clipboard.setData(
        ClipboardData(
          text:
              'https://app.craftsky.social/search/advanced?criteria=${_encode(applied!)}',
        ),
      );
      if (mounted && current) context.showInfo('Search link copied.');
    } on Object {
      if (current) {
        setState(() => notice = 'Could not copy the link. Please try again.');
      }
    }
  }

  void detail(String key, List<String> values) => setState(() {
    final next = {...filters};
    if (values.isEmpty) {
      next.remove(key);
    } else {
      next[key] = values;
      draft['postType'] = 'projects';
    }
    draft['projectFilters'] = next;
  });
  Widget select(String key, String label, {String? fallback}) {
    final options = _choices[key] ?? {'all': 'All', 'any': 'Any'};
    return CraftskySingleSelectInput<String>(
      label: label,
      clearable: false,
      value: draft[key] as String? ?? fallback ?? '',
      options: [
        for (final e in options.entries)
          CraftskySelectOption(value: e.key, label: e.value),
      ],
      onChanged: (v) {
        if (v == null) return;
        if (guest && key == 'author' && v != '') {
          unawaited(showGuestSignIn(context, ref));
          return;
        }
        setState(() {
          draft[key] = v;
          if (key == 'postType' && v != 'projects') {
            draft.remove('projectFilters');
          }
          if (key == 'date' && v != 'custom') {
            draft
              ..remove('from')
              ..remove('to');
          }
        });
      },
    );
  }

  Widget multi(String key, String label, List<ProjectOption> options) =>
      CraftskySearchableMultiSelectInput<String>(
        label: label,
        options: [
          for (final o in options)
            CraftskySelectOption(value: o.value, label: o.label),
        ],
        values: key == 'crafts' ? crafts : _values(filters, key),
        maxSelected: key == 'crafts'
            ? options.length
            : ProjectOptionCatalogs.maxFilterValuesPerFamily,
        onChanged: (values) {
          if (key != 'crafts') {
            detail(key, values);
            return;
          }
          setState(() {
            draft['crafts'] = values;
            if (filters.keys.any((k) => !_shared.contains(k))) {
              draft['projectFilters'] = {...filters}
                ..removeWhere((k, _) => !_shared.contains(k));
              notice =
                  'Craft-specific filters cleared because the crafts changed.';
            }
          });
        },
      );
  List<Widget> form() => [
    for (final e in _termInputs.entries) ...[
      CraftskyTextInput(
        controller: inputs[e.key],
        label: e.value.label,
        hintText: '#hastags, words or "exact phrases"',
        onChanged: (_) => updateTerms(),
      ),
      if (draftTerms(e.key).isNotEmpty)
        Wrap(
          spacing: 8,
          children: [
            for (final term in draftTerms(e.key))
              InputChip(
                label: Text(chipLabel(term), overflow: TextOverflow.ellipsis),
                deleteButtonTooltipMessage:
                    'Remove ${e.value.label}: ${chipLabel(term)}',
                onDeleted: () {
                  inputs[e.key]!.text = (draftTerms(
                    e.key,
                  )..remove(term)).join(' ');
                  updateTerms();
                },
              ),
          ],
        ),
      if (e.key == 'keywords')
        select('keywordMode', 'Match terms', fallback: 'all'),
    ],
    select('postType', 'Post type'),
    multi('crafts', 'Crafts', ProjectOptionCatalogs.craftTypes),
    if (draft['postType'] != 'regular') ...[
      Text('Project filters', style: Theme.of(context).textTheme.titleMedium),
      multi('status', 'Status', ProjectOptionCatalogs.statuses),
      multi(
        'patternDifficulty',
        'Pattern difficulty',
        ProjectOptionCatalogs.patternDifficulties,
      ),
      CheckboxListTile(
        title: const Text('Self drafted'),
        value: filters.containsKey('selfDrafted'),
        onChanged: (yes) => detail('selfDrafted', yes == true ? ['true'] : []),
      ),
      if (craft case final c?) ...[
        if (projectItemSelectOptions(c).isNotEmpty)
          CraftskySearchableMultiSelectInput<String>(
            label: c == ProjectOptionCatalogs.dyeingCraftToken
                ? 'Dyed item'
                : 'Project type',
            options: projectItemSelectOptions(c),
            values: _values(filters, 'projectItem'),
            maxSelected: ProjectOptionCatalogs.maxFilterValuesPerFamily,
            onChanged: (v) => detail('projectItem', v),
          ),
        for (final d in ProjectDetailFilters.forCraft(c))
          multi(d.family.name, d.labelFor(c), d.allOptionsFor(c)),
      ],
    ],
    select('date', 'Date posted'),
    if (draft['date'] == 'custom')
      for (final key in ['from', 'to'])
        _RangeDateField(
          label: key == 'from' ? 'From' : 'To',
          date: rangeDate(key),
          firstDate: key == 'to' ? rangeDate('from') : null,
          lastDate: key == 'from' ? rangeDate('to') : null,
          onChanged: (day) {
            if (current) {
              setState(
                () => draft[key] = day.toIso8601String().split('T').first,
              );
            }
          },
        ),
    select('media', 'Media'),
    select('author', 'Posted by'),
  ];
  @override
  Widget build(BuildContext context) {
    if (!guest) {
      ref.listen(saveRecentSearchProvider, (_, next) {
        if (next.hasError) {
          setState(() => notice = 'Search history could not be saved.');
        }
      });
    }
    final canCancel = editing && applied != null;
    return PopScope<Object?>(
      canPop: !canCancel,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && canCancel) setState(() => editing = false);
      },
      child: Navigator(
        pages: [
          MaterialPage<void>(
            key: const ValueKey('results'),
            name: 'advanced-results',
            child: resultsPage(),
          ),
          if (editing)
            MaterialPage<void>(
              key: const ValueKey('filters'),
              name: 'advanced-filters',
              child: PopScope<void>(
                canPop: canCancel,
                child: editorPage(),
              ),
            ),
        ],
        onDidRemovePage: (page) {
          if (page.name == 'advanced-filters' && editing && applied != null) {
            setState(() => editing = false);
          }
        },
      ),
    );
  }

  Widget editorPage() {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: applied != null ? const BackButton() : outerBack(),
        title: const Text('Advanced search'),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: busy ? null : clearFilters,
                child: const Text('Clear all filters'),
              ),
              FilledButton(
                onPressed: busy || !enabled ? null : () => run(snapshot()),
                child: const Text('Show results'),
              ),
            ],
          ),
        ),
      ),
      body: SingleChildScrollView(
        controller: editorScroll,
        padding: const EdgeInsets.all(16),
        child: Column(
          key: ValueKey(resetCount),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            if (notice != null) Text(notice!),
            ...form(),
          ],
        ),
      ),
    );
  }

  Widget? outerBack() => Navigator.of(context).canPop()
      ? BackButton(onPressed: () => Navigator.of(context).maybePop())
      : null;

  void editFilters() {
    setState(() {
      restore(applied!);
      submittedText.forEach((key, value) => inputs[key]!.text = value);
      notice = null;
      editing = true;
    });
  }

  Widget sortMenu(_Criteria criteria) {
    final canRank = _values(criteria, 'keywords').isNotEmpty;
    final sort = criteria['sort'] as String?;
    return SortMenuButton<String>(
      enabled: !busy,
      selectedValue: sort == 'chronological' ? '' : sort ?? '',
      options: [
        for (final key in ['relevant', '', 'oldest', 'popular'])
          SortMenuOption(
            value: key,
            label: _choices['sort']![key]!,
            enabled: key != 'relevant' || canRank,
            description: key == 'relevant' && !canRank
                ? 'Add a keyword or phrase to rank results.'
                : null,
            icon: switch (key) {
              'relevant' => CraftskyIcons.search,
              'oldest' => CraftskyIcons.history,
              'popular' => CraftskyIcons.trending,
              _ => CraftskyIcons.schedule,
            },
          ),
      ],
      onChanged: (value) {
        final next = {...criteria}..remove('sort');
        if (value.isNotEmpty) next['sort'] = value;
        unawaited(run(next, sorting: true));
      },
    );
  }

  Widget resultToolbar(_Criteria criteria) {
    final crafts = _values(criteria, 'crafts');
    final parts = _summaryParts(criteria);
    const limit = 3;
    final badges = expanded ? crafts : crafts.take(limit).toList();
    final labels = (expanded ? parts : parts.take(limit)).skip(crafts.length);
    final hidden = parts.length - limit;
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                for (final badge in badges)
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: kMinInteractiveDimension,
                    ),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: CraftBadges(crafts: [badge]),
                    ),
                  ),
                if (labels.isNotEmpty)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: badges.isEmpty ? kMinInteractiveDimension : 0,
                    ),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: Text(
                        labels.join(' · '),
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ),
                if (hidden > 0)
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 28),
                      alignment: AlignmentDirectional.centerStart,
                    ),
                    onPressed: () => setState(() => expanded = !expanded),
                    child: Text(expanded ? 'Show less' : '+$hidden more'),
                  ),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Flexible(
                  child: ChunkyButton(
                    variant: ChunkyButtonVariant.secondary,
                    onPressed: busy ? null : editFilters,
                    style: const ButtonStyle(
                      padding: WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        Icon(CraftskyIconsBold.adjustments),
                        Flexible(child: Text('Edit filters')),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Copy search link',
                  onPressed: copy,
                  color: theme.colorScheme.primary,
                  icon: const Icon(CraftskyIcons.link, size: 22),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget resultsPage() {
    final cards = posts;
    return Scaffold(
      appBar: AppBar(
        leading: outerBack(),
        title: const Text('Search results', overflow: TextOverflow.ellipsis),
        actions: [
          if (applied != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 16),
              child: sortMenu(applied!),
            ),
        ],
      ),
      body: CustomScrollView(
        controller: scroll,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  if (applied != null) resultToolbar(applied!),
                  if (notice != null) Text(notice!),
                  if (busy && cards != null) const LinearProgressIndicator(),
                  if (cards != null && cards.isEmpty && !busy)
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 260),
                      child: const CraftskyEmptyState(
                        icon: CraftskyIcons.search,
                        title: 'No results found',
                        subtitle: 'Try a different keyword or remove a filter.',
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (busy && cards == null)
            CraftskySkeletonSliverList(
              itemCount: 3,
              itemBuilder: (context, index) => PostCardSkeleton(
                showMedia: index == 0,
              ),
            ),
          if (cards != null)
            SliverList.builder(
              itemCount: cards.length,
              itemBuilder: (context, index) {
                final post = cards[index];
                return PostCard(
                  post: post,
                  collapseBody: true,
                  imageInteractionMode: PostCardImageInteractionMode.navigate,
                  hideWhenAuthorProtected: true,
                  onOpenPost: (imageCid) => PostThreadRoute(
                    imageCid: imageCid,
                    did: post.author.did,
                    rkey: post.rkey,
                  ).push<void>(context),
                  onReport:
                      !guest && post.author.did != widget.audience.viewerDid
                      ? () => showPostReportSheet(context, ref, post)
                      : null,
                );
              },
            ),
          if (cursor != null)
            SliverToBoxAdapter(
              child: TextButton(
                onPressed: busy ? null : () => run(applied!, more: true),
                child: const Text('Load more'),
              ),
            ),
        ],
      ),
    );
  }
}

class _RangeDateField extends StatefulWidget {
  const new({
    required this.label,
    required this.date,
    required this.firstDate,
    required this.lastDate,
    required this.onChanged,
  });

  final String label;
  final DateTime? date;
  final DateTime? firstDate;
  final DateTime? lastDate;
  final ValueChanged<DateTime> onChanged;

  @override
  State<_RangeDateField> createState() => _RangeDateFieldState();
}

class _RangeDateFieldState extends State<_RangeDateField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    // Avoid restoring focus to the searchable Date posted menu on dialog pop.
    FocusManager.instance.primaryFocus?.unfocus();
    final first = widget.firstDate ?? DateTime(1);
    final last = widget.lastDate ?? DateTime(9999, 12, 31);
    var initial = widget.date ?? DateTime.now();
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    final day = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: last,
      initialDate: initial,
    );
    if (mounted && day != null) widget.onChanged(day);
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final date = widget.date;
    final value = date == null ? null : localizations.formatCompactDate(date);
    return CraftskyFieldScaffold(
      label: widget.label,
      focusNode: _focus,
      semanticValue: value,
      semanticHint: localizations.datePickerHelpText,
      child: InkWell(
        focusNode: _focus,
        onTap: _pick,
        child: Builder(
          builder: (context) => InputDecorator(
            isFocused: Focus.of(context).hasFocus,
            isEmpty: value == null,
            decoration: InputDecoration(
              hintText: localizations.dateHelpText,
              suffixIcon: const Icon(CraftskyIconsBold.eventDatePicker),
            ),
            child: Text(
              value ?? '',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
        ),
      ),
    );
  }
}
