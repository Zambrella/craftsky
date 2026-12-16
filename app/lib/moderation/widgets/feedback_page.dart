import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/shared/api/providers/dio_provider.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openFeedback(BuildContext context) async {
  await Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => const FeedbackPage(),
      fullscreenDialog: true,
    ),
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
  const new({this.send = sendFeedback, super.key});
  final Future<bool> Function(String, String) send;
  @override
  State<FeedbackPage> createState() => _FeedbackPageState();
}

class _FeedbackPageState extends State<FeedbackPage> {
  final details = TextEditingController();
  String? category;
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
    if (busy ||
        category == null ||
        message.isEmpty ||
        message.runes.length > 1000) {
      return;
    }
    setState(() {
      busy = true;
      failed = false;
    });
    var accepted = false;
    try {
      accepted = await widget.send(category!, message);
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
    final options = {
      'childSafety': l.feedbackChild,
      'safetyConcern': l.feedbackSafety,
      'bug': l.feedbackBug,
      'feedback': l.feedbackIdea,
    };
    return Scaffold(
      appBar: AppBar(title: Text(l.navigationFeedback)),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (sent) ...[
                  Semantics(liveRegion: true, child: Text(l.feedbackReceived)),
                  const SizedBox(height: 16),
                  ChunkyButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(l.feedbackDone),
                  ),
                ] else ...[
                  Text(l.feedbackIntro),
                  const SizedBox(height: 12),
                  for (final entry in options.entries)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      selected: category == entry.key,
                      leading: Icon(
                        category == entry.key
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                      ),
                      title: Text(entry.value),
                      onTap: busy
                          ? null
                          : () => setState(() {
                              category = entry.key;
                              failed = false;
                            }),
                    ),
                  if (category != null) ...[
                    if (category == 'childSafety' ||
                        category == 'safetyConcern')
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(l.feedbackWarning),
                      ),
                    TextField(
                      controller: details,
                      enabled: !busy,
                      minLines: 4,
                      maxLines: 8,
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}
