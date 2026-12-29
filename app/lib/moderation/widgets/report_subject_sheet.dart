import 'dart:async';

import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/moderation/models/report_reason.dart';
import 'package:craftsky_app/moderation/models/report_submission.dart';
import 'package:craftsky_app/shared/widgets/form_action_layout.dart';
import 'package:craftsky_app/theme/brand_text_field.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:form_builder_validators/form_builder_validators.dart';
import 'package:material_ui/material_ui.dart';

enum ReportSubjectType {
  post,
  comment,
  reply,
  profile,
  event,
  profileLink,
  collection,
}

class ReportSubjectSheet extends StatefulWidget {
  const new({
    required this.subjectType,
    required this.onSubmit,
    super.key,
    this.isSubmitting = false,
    this.submitError,
    this.onChanged,
    this.onExternalRoute,
    this.showContactEmail = false,
  });

  final ReportSubjectType subjectType;
  final void Function(ReportSubmission submission) onSubmit;
  final bool isSubmitting;
  final String? submitError;
  final VoidCallback? onChanged;
  final Future<bool> Function(Uri uri)? onExternalRoute;
  final bool showContactEmail;

  @override
  State<ReportSubjectSheet> createState() => _ReportSubjectSheetState();
}

class _ReportSubjectSheetState extends State<ReportSubjectSheet> {
  static const _groupField = 'group';
  static const _reasonField = 'reason';
  static const _detailsMaxLength = 1000;

  final _formKey = GlobalKey<FormBuilderState>();
  final _detailsController = TextEditingController();
  final _contactEmailController = TextEditingController();
  bool _contactEmailInvalid = false;
  final _detailsFocusNode = FocusNode(debugLabel: 'reportDetails');
  ReportGroup? _group;
  ReportReason? _reason;
  String _details = '';

  bool get _detailsTooLong => _details.length > _detailsMaxLength;
  bool get _canSubmit => !widget.isSubmitting;

  @override
  void dispose() {
    _detailsController.dispose();
    _contactEmailController.dispose();
    _detailsFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    final swatches = theme.extension<BrandSwatchTheme>()!;
    final title = switch (widget.subjectType) {
      ReportSubjectType.post => l10n.postReportAction,
      ReportSubjectType.comment => l10n.commentReportAction,
      ReportSubjectType.reply => l10n.replyReportAction,
      ReportSubjectType.profile => l10n.profileReportAction,
      ReportSubjectType.event => l10n.businessEventReportAction,
      ReportSubjectType.collection => 'Report collection',
      ReportSubjectType.profileLink => l10n.profileLinkReport,
    };
    return Scaffold(
      backgroundColor: swatches.paper,
      appBar: AppBar(
        title: Text(title),
      ),
      body: FormActionLayout(
        keyboardVisible: MediaQuery.viewInsetsOf(context).bottom > 0,
        label: l10n.reportSubmit,
        actionKey: const Key('report-submit'),
        onPressed: _canSubmit ? _submit : null,
        actionChild: widget.isSubmitting
            ? const StitchProgressIndicator(size: 18)
            : null,
        contentBuilder: (_, clearance) => SafeArea(
          top: false,
          bottom: false,
          child: SingleChildScrollView(
            key: const ValueKey('reportSubjectRouteScrollView'),
            padding: EdgeInsets.fromLTRB(
              spacing.sp4,
              spacing.sp4,
              spacing.sp4,
              spacing.sp6 + clearance,
            ),
            child: FormBuilder(
              key: _formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _group == null
                        ? l10n.reportGroupTitle
                        : l10n.reportReasonTitle,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: spacing.sp2),
                  if (_group == null)
                    FormBuilderRadioGroup<ReportGroup>(
                      name: _groupField,
                      enabled: !widget.isSubmitting,
                      onChanged: (group) {
                        if (group == null) return;
                        setState(() {
                          _group = group;
                          _reason = group == ReportGroup.intellectualProperty
                              ? ReportReason.intellectualProperty
                              : null;
                        });
                        widget.onChanged?.call();
                      },
                      decoration: _radioDecoration,
                      options: [
                        for (final group in ReportGroup.values)
                          FormBuilderFieldOption<ReportGroup>(
                            value: group,
                            child: Text(group.label(l10n)),
                          ),
                      ],
                      orientation: OptionsOrientation.vertical,
                      validator: FormBuilderValidators.required(),
                    )
                  else ...[
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: widget.isSubmitting
                            ? null
                            : () {
                                setState(() {
                                  _group = null;
                                  _reason = null;
                                });
                                widget.onChanged?.call();
                              },
                        child: Text(l10n.reportChangeCategory),
                      ),
                    ),
                    if (_group != ReportGroup.intellectualProperty)
                      FormBuilderRadioGroup<ReportReason>(
                        name: _reasonField,
                        enabled: !widget.isSubmitting,
                        onChanged: (reason) {
                          setState(() => _reason = reason);
                          widget.onChanged?.call();
                        },
                        decoration: _radioDecoration,
                        options: [
                          for (final reason in _group!.reasons)
                            FormBuilderFieldOption<ReportReason>(
                              value: reason,
                              child: Text(reason.label(l10n)),
                            ),
                        ],
                        orientation: OptionsOrientation.vertical,
                        validator: FormBuilderValidators.required(),
                      ),
                    if (_guidance(l10n) case final guidance?) ...[
                      SizedBox(height: spacing.sp2),
                      Text(
                        guidance,
                        key: const ValueKey('reportSafetyGuidance'),
                      ),
                    ],
                    if (_group != ReportGroup.intellectualProperty) ...[
                      SizedBox(height: spacing.sp3),
                      BrandTextField(
                        label: l10n.reportDetailsLabel,
                        controller: _detailsController,
                        focusNode: _detailsFocusNode,
                        helperText: '${_details.length}/$_detailsMaxLength',
                        helperAlignment: AlignmentDirectional.centerEnd,
                        minLines: 4,
                        maxLines: 4,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        textCapitalization: TextCapitalization.sentences,
                        enabled: !widget.isSubmitting,
                        onChanged: (value) {
                          setState(() => _details = value);
                          widget.onChanged?.call();
                        },
                        errorText: _detailsTooLong
                            ? l10n.reportDetailsTooLong
                            : null,
                      ),
                      if (widget.showContactEmail) ...[
                        SizedBox(height: spacing.sp3),
                        BrandTextField(
                          label: l10n.reportContactEmailLabel,
                          controller: _contactEmailController,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.email],
                          autocorrect: false,
                          enabled: !widget.isSubmitting,
                          helperText: l10n.reportContactEmailHelp,
                          errorText: _contactEmailInvalid
                              ? l10n.reportContactEmailInvalid
                              : null,
                          onChanged: (_) {
                            setState(() => _contactEmailInvalid = false);
                            widget.onChanged?.call();
                          },
                        ),
                      ],
                    ],
                  ],
                  if (widget.submitError case final error?) ...[
                    SizedBox(height: spacing.sp2),
                    Text(
                      error,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _submit() {
    if (widget.isSubmitting) return;
    final reason = _reason;
    if (reason == null) {
      _formKey.currentState?.saveAndValidate();
      return;
    }
    if (reason.destination == ReportDestination.intellectualPropertyEmail) {
      final launcher = widget.onExternalRoute;
      if (launcher != null) unawaited(launcher(reason.externalUri));
      return;
    }
    final formValid = _formKey.currentState?.saveAndValidate() ?? false;
    if (!formValid || _detailsTooLong) return;
    final email = _contactEmailController.text.trim();
    if (widget.showContactEmail &&
        email.isNotEmpty &&
        (email.length > 254 || FormBuilderValidators.email()(email) != null)) {
      setState(() => _contactEmailInvalid = true);
      return;
    }

    final trimmed = _details.trim();
    widget.onSubmit(
      ReportSubmission(
        reasonType: reason.reasonType,
        details: trimmed.isEmpty ? null : trimmed,
        contactEmail: widget.showContactEmail && email.isNotEmpty
            ? email
            : null,
      ),
    );
  }

  InputDecoration get _radioDecoration => const InputDecoration(
    border: InputBorder.none,
    contentPadding: EdgeInsets.zero,
    filled: false,
  );

  String? _guidance(AppLocalizations l10n) {
    if (_group == ReportGroup.childSafety) {
      return l10n.reportChildSafetyGuidance;
    }
    if (_group == ReportGroup.intellectualProperty) {
      return l10n.reportIntellectualPropertyGuidance;
    }
    if (_reason == ReportReason.immediateDanger) {
      return l10n.reportImmediateDangerGuidance;
    }
    return null;
  }
}
