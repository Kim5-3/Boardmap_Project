import 'package:flutter/material.dart';

import '../design/tokens.dart';

/// Visual pieces for the sign-in and registration panels.

bool _isDark(BuildContext context) => Theme.of(context).brightness == Brightness.dark;

/// Accent for links, icons, and focus rings on the auth forms.
/// Light mode: navy. Dark mode: bright teal, which reads clearly on dark navy.
Color authAccent(BuildContext context) => _isDark(context) ? const Color(0xFF5CC8BD) : BmColors.primary;

/// Soft gradient backdrop with blurred brand-colored glows and a faint dot grid.
class AuthBackdrop extends StatelessWidget {
  const AuthBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = _isDark(context);
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF0E1624), Color(0xFF111C2E), Color(0xFF0B1320)]
              : const [Color(0xFFF7F9FC), Color(0xFFEEF3F9), Color(0xFFE8F4F2)],
        ),
      ),
      // The content sizes the stack, so this works both in a fixed-height panel
      // (desktop) and inside the phone layout's scrolling column.
      child: Stack(fit: StackFit.passthrough, clipBehavior: Clip.hardEdge, children: [
        Positioned(top: -120, right: -80, child: _Glow(size: 340, color: dark ? const Color(0x3316A89D) : const Color(0x2E16A89D))),
        Positioned(bottom: -140, left: -100, child: _Glow(size: 380, color: dark ? const Color(0x402D6CA8) : const Color(0x262D6CA8))),
        Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _DotGridPainter(dark ? const Color(0x14FFFFFF) : const Color(0x12173B63))))),
        LayoutBuilder(
          // Fill a fixed-height panel (desktop); size to content in a scrolling column (phone).
          builder: (context, c) => c.hasBoundedHeight ? SizedBox(height: c.maxHeight, child: child) : child,
        ),
      ]),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
      ),
    ),
  );
}

class _DotGridPainter extends CustomPainter {
  _DotGridPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    const gap = 22.0;
    for (var y = gap / 2; y < size.height; y += gap) {
      for (var x = gap / 2; x < size.width; x += gap) {
        canvas.drawCircle(Offset(x, y), 1.1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DotGridPainter oldDelegate) => oldDelegate.color != color;
}

/// The elevated form card with a brand gradient accent bar along the top.
class AuthCard extends StatelessWidget {
  const AuthCard({super.key, required this.child, this.padding = const EdgeInsets.all(30)});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final dark = _isDark(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF151F31) : Colors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: dark ? const Color(0xFF2A3850) : scheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: dark ? const Color(0x40000000) : const Color(0x14102B49),
            blurRadius: 32,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          height: 5,
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xFF1F4E7A), BmColors.secondary, Color(0xFF5CC8BD)]),
          ),
        ),
        Padding(padding: padding, child: child),
      ]),
    );
  }
}

/// Small rounded badge with an icon, for trust points under the heading.
class AuthTrustChip extends StatelessWidget {
  const AuthTrustChip({super.key, required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final dark = _isDark(context);
    final accent = authAccent(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF1B2A3F) : const Color(0xFFF0F5FA),
        borderRadius: BorderRadius.circular(BmRadius.pill),
        border: Border.all(color: dark ? const Color(0xFF2A3850) : const Color(0xFFE0E8F1)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 15, color: accent),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurface)),
      ]),
    );
  }
}

/// Full-width primary action with a navy-to-teal gradient and white text in both themes.
class AuthGradientButton extends StatelessWidget {
  const AuthGradientButton({super.key, required this.onPressed, required this.child, this.height = 52});
  final VoidCallback? onPressed;
  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Opacity(
      opacity: enabled ? 1 : .55,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: const LinearGradient(colors: [Color(0xFF1F4E7A), Color(0xFF137A72)]),
          boxShadow: enabled
              ? const [BoxShadow(color: Color(0x2E137A72), blurRadius: 16, offset: Offset(0, 4))]
              : const [],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onPressed,
            child: SizedBox(
              height: height,
              child: Center(
                child: DefaultTextStyle.merge(
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700),
                  child: IconTheme.merge(data: const IconThemeData(color: Colors.white), child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
