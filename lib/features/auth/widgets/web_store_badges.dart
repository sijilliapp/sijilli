// 📍 lib/features/auth/widgets/web_store_badges.dart
// 📱 أزرار متجري App Store و Google Play الرسمية (تظهر على واجهة الويب sijilli.com فقط)

import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class WebStoreBadges extends StatelessWidget {
  /// للاختبارات أو المعاينة فقط؛ افتراضياً تظهر الأزرار على الويب حصراً
  final bool forceVisible;

  const WebStoreBadges({
    super.key,
    this.forceVisible = false,
  });

  static const String iosStoreUrl = 'https://apps.apple.com/app/id6774204205';
  static const String androidStoreUrl =
      'https://play.google.com/store/apps/details?id=com.sijilli.app';

  Future<void> _openStoreUrl(String url) async {
    try {
      final uri = Uri.parse(url);
      await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
        webOnlyWindowName: '_blank',
      );
    } catch (e) {
      debugPrint('⚠️ [WebStoreBadges] Failed to open store URL ($url): $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb && !forceVisible) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';

    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isAr ? 'احصل على تطبيق سجلي' : 'Get the Sijilli App',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                ),
              ),
              const SizedBox(height: 10),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  children: [
                    Expanded(
                      child: _OfficialStoreBadge(
                        topLabel: isAr ? 'حمّله من' : 'Download on the',
                        storeName: 'App Store',
                        isTopLabelRtl: isAr,
                        icon: const CustomPaint(
                          size: Size(20, 24),
                          painter: _AppleLogoPainter(),
                        ),
                        onTap: () => _openStoreUrl(iosStoreUrl),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _OfficialStoreBadge(
                        topLabel: isAr ? 'احصل عليه من' : 'GET IT ON',
                        storeName: 'Google Play',
                        isTopLabelRtl: isAr,
                        icon: const CustomPaint(
                          size: Size(21, 23),
                          painter: _GooglePlayLogoPainter(),
                        ),
                        onTap: () => _openStoreUrl(androidStoreUrl),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OfficialStoreBadge extends StatefulWidget {
  final String topLabel;
  final String storeName;
  final bool isTopLabelRtl;
  final Widget icon;
  final VoidCallback onTap;

  const _OfficialStoreBadge({
    required this.topLabel,
    required this.storeName,
    required this.isTopLabelRtl,
    required this.icon,
    required this.onTap,
  });

  @override
  State<_OfficialStoreBadge> createState() => _OfficialStoreBadgeState();
}

class _OfficialStoreBadgeState extends State<_OfficialStoreBadge> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseBg = isDark ? const Color(0xFF161B26) : const Color(0xFF0D1117);
    final hoverBg = isDark ? const Color(0xFF1F2737) : const Color(0xFF1C2331);
    final baseBorder = isDark ? Colors.white24 : const Color(0xFF2B3445);
    final hoverBorder = isDark ? Colors.white54 : const Color(0xFF4B5563);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        height: 48,
        decoration: BoxDecoration(
          color: _isHovered ? hoverBg : baseBg,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: _isHovered ? hoverBorder : baseBorder,
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: _isHovered ? 0.22 : 0.12),
              blurRadius: _isHovered ? 10 : 5,
              offset: Offset(0, _isHovered ? 4 : 2),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(11),
            splashColor: Colors.white12,
            highlightColor: Colors.white10,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  widget.icon,
                  const SizedBox(width: 9),
                  Flexible(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.topLabel,
                          textDirection: widget.isTopLabelRtl
                              ? TextDirection.rtl
                              : TextDirection.ltr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFD1D5DB),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w400,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          widget.storeName,
                          textDirection: TextDirection.ltr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.25,
                            height: 1.15,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// شعار Apple الرسمي (Vector نقي بدون اعتماد على صور خارجية)
class _AppleLogoPainter extends CustomPainter {
  const _AppleLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final body = Path()
      ..moveTo(w * 0.818, h * 0.525)
      ..cubicTo(w * 0.816, h * 0.405, w * 0.916, h * 0.347, w * 0.921, h * 0.344)
      ..cubicTo(w * 0.865, h * 0.262, w * 0.778, h * 0.251, w * 0.747, h * 0.249)
      ..cubicTo(w * 0.674, h * 0.241, w * 0.603, h * 0.292, w * 0.566, h * 0.292)
      ..cubicTo(w * 0.528, h * 0.292, w * 0.471, h * 0.250, w * 0.409, h * 0.251)
      ..cubicTo(w * 0.329, h * 0.252, w * 0.255, h * 0.298, w * 0.214, h * 0.370)
      ..cubicTo(w * 0.130, h * 0.515, w * 0.193, h * 0.730, w * 0.274, h * 0.847)
      ..cubicTo(w * 0.314, h * 0.905, w * 0.362, h * 0.969, w * 0.424, h * 0.967)
      ..cubicTo(w * 0.484, h * 0.965, w * 0.507, h * 0.928, w * 0.580, h * 0.928)
      ..cubicTo(w * 0.653, h * 0.928, w * 0.674, h * 0.967, w * 0.737, h * 0.966)
      ..cubicTo(w * 0.802, h * 0.965, w * 0.843, h * 0.907, w * 0.883, h * 0.849)
      ..cubicTo(w * 0.929, h * 0.782, w * 0.948, h * 0.717, w * 0.949, h * 0.714)
      ..cubicTo(w * 0.947, h * 0.713, w * 0.820, h * 0.664, w * 0.818, h * 0.525)
      ..close();

    final leaf = Path()
      ..moveTo(w * 0.700, h * 0.172)
      ..cubicTo(w * 0.733, h * 0.131, w * 0.755, h * 0.075, w * 0.749, h * 0.018)
      ..cubicTo(w * 0.701, h * 0.020, w * 0.642, h * 0.050, w * 0.608, h * 0.090)
      ..cubicTo(w * 0.578, h * 0.125, w * 0.551, h * 0.182, w * 0.558, h * 0.237)
      ..cubicTo(w * 0.612, h * 0.241, w * 0.667, h * 0.211, w * 0.700, h * 0.172)
      ..close();

    canvas.drawPath(body, paint);
    canvas.drawPath(leaf, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// شعار Google Play الرسمي بألوانه الأربعة القياسية (Vector نقي)
class _GooglePlayLogoPainter extends CustomPainter {
  const _GooglePlayLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final leftTop = Offset(w * 0.06, h * 0.04);
    final leftBottom = Offset(w * 0.06, h * 0.96);
    final center = Offset(w * 0.58, h * 0.50);
    final topRight = Offset(w * 0.76, h * 0.34);
    final bottomRight = Offset(w * 0.76, h * 0.66);
    final rightTip = Offset(w * 0.97, h * 0.50);

    final clipPath = Path()
      ..moveTo(leftTop.dx, leftTop.dy + 2)
      ..quadraticBezierTo(leftTop.dx, leftTop.dy, leftTop.dx + 2.2, leftTop.dy + 1)
      ..lineTo(rightTip.dx - 1.5, rightTip.dy - 1.2)
      ..quadraticBezierTo(rightTip.dx + 1, rightTip.dy, rightTip.dx - 1.5, rightTip.dy + 1.2)
      ..lineTo(leftBottom.dx + 2.2, leftBottom.dy - 1)
      ..quadraticBezierTo(leftBottom.dx, leftBottom.dy, leftBottom.dx, leftBottom.dy - 2)
      ..close();

    canvas.save();
    canvas.clipPath(clipPath);

    final bluePath = Path()
      ..moveTo(leftTop.dx, leftTop.dy)
      ..lineTo(center.dx, center.dy)
      ..lineTo(leftBottom.dx, leftBottom.dy)
      ..close();
    canvas.drawPath(bluePath, Paint()..color = const Color(0xFF4285F4));

    final greenPath = Path()
      ..moveTo(leftTop.dx, leftTop.dy)
      ..lineTo(topRight.dx, topRight.dy)
      ..lineTo(center.dx, center.dy)
      ..close();
    canvas.drawPath(greenPath, Paint()..color = const Color(0xFF34A853));

    final redPath = Path()
      ..moveTo(leftBottom.dx, leftBottom.dy)
      ..lineTo(center.dx, center.dy)
      ..lineTo(bottomRight.dx, bottomRight.dy)
      ..close();
    canvas.drawPath(redPath, Paint()..color = const Color(0xFFEA4335));

    final yellowPath = Path()
      ..moveTo(topRight.dx, topRight.dy)
      ..lineTo(rightTip.dx, rightTip.dy)
      ..lineTo(bottomRight.dx, bottomRight.dy)
      ..lineTo(center.dx, center.dy)
      ..close();
    canvas.drawPath(yellowPath, Paint()..color = const Color(0xFFFBBC05));

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
