import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

class ChallengeIcon extends StatelessWidget {
  const new({required this.svg, required this.size, super.key});

  final String? svg;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(CraftskyIcons.trophy, size: size);
    final artwork = svg;
    if (artwork == null) return fallback;
    return SvgPicture.string(
      artwork,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(
        Theme.of(context).colorScheme.onSurface,
        BlendMode.srcIn,
      ),
      errorBuilder: (_, _, _) => fallback,
    );
  }
}
