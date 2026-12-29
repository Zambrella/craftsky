import 'package:craftsky_app/collections/collection_api.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/moderation/providers/moderation_providers.dart';
import 'package:craftsky_app/moderation/widgets/report_subject_sheet.dart';
import 'package:craftsky_app/shared/api/api_unwrap.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class CollectionReport extends ConsumerStatefulWidget {
  const new({required this.id, super.key});
  final GalleryId id;
  @override
  ConsumerState<CollectionReport> createState() => _ReportState();
}

class _ReportState extends ConsumerState<CollectionReport> {
  bool busy = false;
  bool failed = false;
  @override
  Widget build(BuildContext context) {
    final api = ref.watch(collectionApiProvider);
    final strings = AppLocalizations.of(context);
    return ReportSubjectSheet(
      subjectType: ReportSubjectType.collection,
      showContactEmail: ref.watch(isGuestBrowsingProvider),
      isSubmitting: busy,
      submitError: failed ? strings.reportSubmitError : null,
      onExternalRoute: ref.read(moderationMailLauncherProvider),
      onSubmit: (submission) async {
        setState(() => busy = true);
        try {
          await unwrapApi(
            () => api.client.post<Json>(
              '${api.path(widget.id)}/reports',
              data: submission.toMap(),
            ),
          );
          if (!context.mounted) return;
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(strings.reportSubmitSuccess)));
          Navigator.pop(context);
        } on Object {
          if (mounted) {
            setState(() {
              failed = true;
              busy = false;
            });
          }
        }
      },
    );
  }
}
