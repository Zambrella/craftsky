import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/collections/collection_api.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/projects/widgets/project_composer_detail_page.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class ProjectCollectionControl extends StatelessWidget {
  const new({
    required this.owner,
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final ActiveAccountLease owner;
  final Set<String> selected;
  final ValueChanged<Set<String>>? onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return IconButton(
      key: const Key('composer-collections-control'),
      color: colors.onSurface,
      tooltip: selected.isEmpty
          ? l10n.collectionDestinationsTitle
          : l10n.collectionDestinationCount(selected.length),
      onPressed: onChanged == null
          ? null
          : () {
              FocusManager.instance.primaryFocus?.unfocus();
              Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => _CollectionPicker(
                    owner: owner,
                    initial: selected,
                    onChanged: onChanged!,
                  ),
                ),
              );
            },
      icon: Badge.count(
        count: selected.length,
        isLabelVisible: selected.isNotEmpty,
        backgroundColor: colors.onSurface,
        textColor: colors.surface,
        child: const Icon(CraftskyIcons.collections),
      ),
    );
  }
}

class _CollectionPicker extends ConsumerStatefulWidget {
  const new({
    required this.owner,
    required this.initial,
    required this.onChanged,
  });
  final ActiveAccountLease owner;
  final Set<String> initial;
  final ValueChanged<Set<String>> onChanged;

  @override
  ConsumerState<_CollectionPicker> createState() => _CollectionPickerState();
}

class _CollectionPickerState extends ConsumerState<_CollectionPicker> {
  late final Set<String> selected = {...widget.initial};

  void _toggle(String key, bool checked) {
    if (ref.read(sessionRegistryProvider).value?.activeLease != widget.owner) {
      return;
    }
    setState(() {
      if (checked) {
        selected.add(key);
      } else {
        selected.remove(key);
      }
    });
    widget.onChanged(Set.unmodifiable(selected));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final provider = collectionListProvider(
      widget.owner.session.account.did.value,
    );
    final current =
        ref.watch(sessionRegistryProvider).value?.activeLease == widget.owner;
    return ProjectComposerDetailPage(
      title: l10n.collectionDestinationsTitle,
      child: !current
          ? const SizedBox.shrink()
          : ref
                .watch(provider)
                .when(
                  loading: () => const LinearProgressIndicator(),
                  error: (_, _) => TextButton(
                    onPressed: () => ref.invalidate(provider),
                    child: Text(l10n.collectionRetryLoadingCollections),
                  ),
                  data: (list) => list.isEmpty
                      ? Text(l10n.collectionNoDestinations)
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final collection in list.map(
                              CollectionSummary.new,
                            ))
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(collection.name),
                                value: selected.contains(collection.key),
                                onChanged: (checked) =>
                                    _toggle(collection.key, checked == true),
                              ),
                          ],
                        ),
                ),
    );
  }
}
