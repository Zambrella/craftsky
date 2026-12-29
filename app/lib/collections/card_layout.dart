import 'dart:ui';

const cardFooterHeight = 65.0;

List<Rect> cardLayout(int count, double height) {
  RangeError.checkValueInInterval(count, 1, 4);
  final area = height - cardFooterHeight;
  if (count == 1) return [Rect.fromLTWH(0, 0, 360, area)];
  final strip = height == 640 ? 134.0 : 101.0;
  const gap = 8 / 3; // Eight pixels at export scale.
  final width = (360 - count * gap) / (count - 1);
  return [
    Rect.fromLTWH(0, 0, 360, area - strip),
    for (var i = 0; i < count - 1; i++)
      Rect.fromLTWH(
        gap + i * (width + gap),
        area - strip + gap,
        width,
        strip - 2 * gap,
      ),
  ];
}
