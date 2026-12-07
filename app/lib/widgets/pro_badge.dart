import 'package:flutter/material.dart';

/// The paid-tier mark: a gold gradient pill with a crown. Deliberately the only
/// gold in the design system, so it reads instantly as "this is the paid build".
class ProBadge extends StatelessWidget {
  const ProBadge({super.key, this.compact = false});

  final bool compact;

  static const _gold = Color(0xFFFFD166);
  static const _amber = Color(0xFFFF9F1C);

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Pro member',
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.85, end: 1),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutBack,
        builder: (context, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 12,
            vertical: compact ? 4 : 6,
          ),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [_gold, _amber]),
            borderRadius: BorderRadius.circular(999),
            boxShadow: [
              BoxShadow(
                color: _amber.withOpacity(0.35),
                blurRadius: 14,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.workspace_premium,
                size: compact ? 14 : 18,
                color: const Color(0xFF3A2600),
              ),
              SizedBox(width: compact ? 4 : 6),
              Text(
                'PRO',
                style: TextStyle(
                  fontSize: compact ? 11 : 13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.4,
                  color: const Color(0xFF3A2600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
