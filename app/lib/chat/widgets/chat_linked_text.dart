import 'package:craftsky_app/chat/models/chat_link_target.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

class ChatLinkedText extends StatefulWidget {
  const new({
    required this.text,
    required this.links,
    required this.onOpen,
    required this.style,
    super.key,
  });

  final String text;
  final List<ChatTextLink> links;
  final ValueChanged<Uri> onOpen;
  final TextStyle? style;

  @override
  State<ChatLinkedText> createState() => _ChatLinkedTextState();
}

class _ChatLinkedTextState extends State<ChatLinkedText> {
  final _recognizers = <TapGestureRecognizer>[];

  void _clear() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final spans = <TextSpan>[];
    var offset = 0;
    for (final link in widget.links) {
      if (offset < link.start) {
        spans.add(TextSpan(text: widget.text.substring(offset, link.start)));
      }
      final recognizer = TapGestureRecognizer()
        ..onTap = () => widget.onOpen(link.uri);
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: widget.text.substring(link.start, link.end),
          recognizer: recognizer,
          style: const TextStyle(decoration: TextDecoration.underline),
        ),
      );
      offset = link.end;
    }
    if (offset < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(offset)));
    }
    return Text.rich(TextSpan(children: spans), style: widget.style);
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }
}
