import 'dart:io';
import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../data/media/photo_store.dart';
import '../../domain/models/medicine.dart';

/// Displays a crisp local medicine photo thumbnail or a color-coded pill shape icon.
class PillBadge extends StatelessWidget {
  const PillBadge({
    super.key,
    required this.shape,
    required this.colorHex,
    this.photoRelPath,
    this.photoStore,
    this.size = 48,
  });

  final PillShape shape;
  final int colorHex;
  final String? photoRelPath;
  final PhotoStore? photoStore;
  final double size;

  static IconData iconForShape(PillShape shape) => switch (shape) {
        PillShape.tablet => Icons.medication_rounded,
        PillShape.capsule => Icons.medication_liquid_outlined,
        PillShape.round => Icons.circle_rounded,
        PillShape.drops => Icons.water_drop_rounded,
        PillShape.syrup => Icons.local_drink_rounded,
        PillShape.injection => Icons.vaccines_rounded,
        PillShape.inhaler => Icons.air_rounded,
        PillShape.sachet => Icons.inventory_2_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final tint = Color(colorHex);
    final file = photoStore?.resolveSafe(photoRelPath);
    if (file != null && file.existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.28),
        child: Image.file(
          File(file.path),
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: (size * 2).round(),
          errorBuilder: (_, _, _) => _fallback(tint),
        ),
      );
    }
    return _fallback(tint);
  }

  Widget _fallback(Color tint) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(color: tint.withValues(alpha: 0.28)),
      ),
      child: Center(
        child: shape == PillShape.capsule
            ? _CapsuleGlyph(color: tint, size: size * 0.46)
            : Icon(iconForShape(shape), color: tint, size: size * 0.5),
      ),
    );
  }
}

class _CapsuleGlyph extends StatelessWidget {
  const _CapsuleGlyph({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: -0.62,
      child: Container(
        width: size * 1.15,
        height: size * 0.54,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size),
          border: Border.all(color: color, width: 2.2),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.horizontal(
                    left: Radius.circular(size),
                  ),
                ),
              ),
            ),
            const Expanded(child: SizedBox()),
          ],
        ),
      ),
    );
  }
}

/// Non-destructive confirmation dialog used before deleting, archiving, or clearing overrides.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Text(title, style: Theme.of(ctx).textTheme.titleLarge),
      content: Text(message, style: Theme.of(ctx).textTheme.bodyMedium),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: AppColors.red)
              : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result == true;
}

/// Wraps an edit trigger with a gentle hold-to-edit progress indicator (prevents accidental taps).
class HoldToEditButton extends StatefulWidget {
  const HoldToEditButton({
    super.key,
    required this.onUnlocked,
    this.label = 'Hold to edit',
    this.holdDuration = const Duration(milliseconds: 650),
  });

  final VoidCallback onUnlocked;
  final String label;
  final Duration holdDuration;

  @override
  State<HoldToEditButton> createState() => _HoldToEditButtonState();
}

class _HoldToEditButtonState extends State<HoldToEditButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: widget.holdDuration,
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _ctrl.reset();
        widget.onUnlocked();
      }
    });

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _ctrl.forward(from: 0),
      onTapUp: (_) => _ctrl.reverse(),
      onTapCancel: () => _ctrl.reverse(),
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Color.lerp(
                AppColors.surfaceMuted,
                AppColors.tealSoft,
                _ctrl.value,
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Color.lerp(
                  AppColors.border,
                  AppColors.teal,
                  _ctrl.value,
                )!,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(
                  width: 16,
                  height: 16,
                  child: _ctrl.value > 0
                      ? CircularProgressIndicator(
                          value: _ctrl.value,
                          strokeWidth: 2.2,
                          color: AppColors.teal,
                        )
                      : const Icon(
                          Icons.lock_open_rounded,
                          size: 15,
                          color: AppColors.inkSecondary,
                        ),
                ),
                const SizedBox(width: 6),
                Text(
                  widget.label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.inkSecondary,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
