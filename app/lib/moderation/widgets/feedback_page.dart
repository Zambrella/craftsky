import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/settings/settings_links.dart';
import 'package:craftsky_app/shared/api/providers/dio_provider.dart';
import 'package:craftsky_app/theme/brand_text_field.dart';
import 'package:craftsky_app/theme/craftsky_context_menu.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openFeedback(
  BuildContext context,
  Future<void> Function(Uri) openLink,
) {
  final l = AppLocalizations.of(context);
  Future<void> report(String reason) async {
    await showCraftskyModal<void>(
      context,
      builder: (_) => FeedbackPage(reason: reason),
    );
  }

  return showCraftskyContextSheet(
    context,
    groups: [
      CraftskyContextMenuGroup(
        items: [
          CraftskyContextMenuItem(
            text: l.feedbackChild,
            icon: CraftskyIcons.privacy,
            onPressed: () => report('childSafety'),
          ),
          CraftskyContextMenuItem(
            text: l.feedbackSafety,
            icon: CraftskyIcons.report,
            onPressed: () => report('safetyConcern'),
          ),
          CraftskyContextMenuItem(
            text: l.feedbackBug,
            icon: CraftskyIcons.comment,
            onPressed: () => openLink(settingsSupportUri),
          ),
        ],
      ),
    ],
  );
}

// No account credentials, device identifier or redirects, even for members.
Future<bool> sendFeedback(String reasonType, String details) async {
  final client = Dio(baseDioOptions()..followRedirects = false);
  try {
    final response = await client.post<Map<String, dynamic>>(
      '/v1/public/feedback/reports',
      data: {'reasonType': reasonType, 'details': details},
    );
    return response.statusCode == 201 &&
        response.data?['status'] == 'accepted' &&
        response.data?['reportId'] is String;
  } finally {
    client.close();
  }
}

class FeedbackPage extends StatefulWidget {
  const new({required this.reason, this.send = sendFeedback, super.key});
  final String reason;
  final Future<bool> Function(String, String) send;
  @override
  State<FeedbackPage> createState() => _FeedbackPageState();
}

class _FeedbackPageState extends State<FeedbackPage> {
  final details = TextEditingController();
  bool busy = false;
  bool sent = false;
  bool failed = false;
  @override
  void dispose() {
    details.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final message = details.text.trim();
    if (busy || message.isEmpty || message.runes.length > 1000) {
      return;
    }
    setState(() {
      busy = true;
      failed = false;
    });
    var accepted = false;
    try {
      accepted = await widget.send(widget.reason, message);
    } on DioException {
      accepted = false;
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      sent = accepted;
      failed = !accepted;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final message = details.text.trim();
    return PopScope(
      canPop: !busy,
      child: CraftskyDialog(
        title: widget.reason == 'childSafety'
            ? l.feedbackChild
            : l.feedbackSafety,
        body: sent
            ? Semantics(liveRegion: true, child: Text(l.feedbackReceived))
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l.feedbackIntro),
                  const SizedBox(height: 12),
                  Text(l.feedbackWarning),
                  const SizedBox(height: 16),
                  BrandTextField(
                    label: l.feedbackDetails,
                    controller: details,
                    enabled: !busy,
                    minLines: 4,
                    maxLines: 6,
                    maxLength: 1000,
                    required: true,
                    keyboardType: TextInputType.multiline,
                    onChanged: (_) => setState(() {}),
                  ),
                  if (failed)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        l.feedbackFailed,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
        actions: [
          if (!sent)
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: Text(l.actionCancel),
            ),
        ],
        primaryAction: sent
            ? CraftskyDialogPrimaryAction(
                label: l.feedbackDone,
                onPressed: () => Navigator.pop(context),
              )
            : CraftskyDialogPrimaryAction(
                label: busy ? l.reportSubmitting : l.reportSubmit,
                onPressed:
                    busy || message.isEmpty || message.runes.length > 1000
                    ? null
                    : submit,
              ),
      ),
    );
  }
}
