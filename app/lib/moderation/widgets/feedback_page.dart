import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/settings/settings_links.dart';
import 'package:craftsky_app/shared/api/providers/dio_provider.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/craftsky_context_menu.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openFeedback(
  BuildContext context,
  Future<void> Function(Uri) openLink,
) {
  final l = AppLocalizations.of(context);
  Future<void> report(String reason) async {
    await showDialog<void>(
      context: context,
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
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.reason == 'childSafety'
                          ? l.feedbackChild
                          : l.feedbackSafety,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  const CloseButton(),
                ],
              ),
              const SizedBox(height: 12),
              if (sent) ...[
                Semantics(liveRegion: true, child: Text(l.feedbackReceived)),
                const SizedBox(height: 16),
                ChunkyButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(l.feedbackDone),
                ),
              ] else ...[
                Text(l.feedbackIntro),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(l.feedbackWarning),
                ),
                TextField(
                  controller: details,
                  enabled: !busy,
                  minLines: 4,
                  maxLines: 6,
                  maxLength: 1000,
                  decoration: InputDecoration(
                    labelText: l.feedbackDetails,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                if (failed)
                  Semantics(
                    liveRegion: true,
                    child: Text(l.feedbackFailed),
                  ),
                const SizedBox(height: 12),
                ChunkyButton(
                  onPressed:
                      busy ||
                          details.text.trim().isEmpty ||
                          details.text.trim().runes.length > 1000
                      ? null
                      : submit,
                  child: Text(busy ? l.reportSubmitting : l.reportSubmit),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
