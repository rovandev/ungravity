import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../theme/ungravity_theme.dart';

class BrandLogo extends StatelessWidget {
  final double size;
  final bool rounded;

  const BrandLogo({super.key, this.size = 32, this.rounded = true});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(rounded ? size * 0.28 : 0),
        border: Border.all(color: UG.border, width: 1),
        color: UG.surface1,
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        'assets/icon.png',
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Center(
          child: Icon(Icons.code_rounded, color: UG.accent, size: size * 0.6),
        ),
      ),
    );
  }
}

class StatusDot extends StatefulWidget {
  final RuntimePhase phase;
  final double size;

  const StatusDot({super.key, required this.phase, this.size = 8});

  @override
  State<StatusDot> createState() => _StatusDotState();
}

class _StatusDotState extends State<StatusDot> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Color _colorFor(RuntimePhase p) {
    switch (p) {
      case RuntimePhase.live:
        return UG.live;
      case RuntimePhase.pushingKernel:
      case RuntimePhase.queued:
      case RuntimePhase.bootingVm:
      case RuntimePhase.loadingModel:
      case RuntimePhase.openingTunnel:
      case RuntimePhase.stopping:
        return UG.warn;
      case RuntimePhase.error:
        return UG.danger;
      case RuntimePhase.offline:
        return UG.textMuted;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _colorFor(widget.phase);
    final shouldPulse = widget.phase.isBusy || widget.phase == RuntimePhase.stopping;
    if (!shouldPulse) {
      return Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          boxShadow: widget.phase == RuntimePhase.live
              ? [BoxShadow(color: c.withValues(alpha: 0.45), blurRadius: 8, spreadRadius: 1)]
              : null,
        ),
      );
    }
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, _) => Opacity(
        opacity: 0.35 + (_ctrl.value * 0.65),
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            color: c,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: c.withValues(alpha: 0.4), blurRadius: 6)],
          ),
        ),
      ),
    );
  }
}

class SurfaceCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final VoidCallback? onTap;
  final double radius;

  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.color,
    this.onTap,
    this.radius = 14,
  });

  @override
  Widget build(BuildContext context) {
    final inner = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? UG.surface1,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: UG.border, width: 1),
      ),
      child: child,
    );
    if (onTap == null) return inner;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: inner,
      ),
    );
  }
}

class MetaChip extends StatelessWidget {
  final String text;
  final IconData? icon;
  final Color? color;

  const MetaChip({super.key, required this.text, this.icon, this.color});

  @override
  Widget build(BuildContext context) {
    final fg = color ?? UG.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: fg.withValues(alpha: 0.22), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: UG.mono(size: 11, color: fg, weight: FontWeight.w500, height: 1.1),
          ),
        ],
      ),
    );
  }
}
