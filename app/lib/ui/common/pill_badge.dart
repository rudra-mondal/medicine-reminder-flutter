import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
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
        PillShape.tablet => LucideIcons.tablets,
        PillShape.capsule => LucideIcons.pill,
        PillShape.round => LucideIcons.disc,
        PillShape.drops => LucideIcons.droplets,
        PillShape.syrup => LucideIcons.flaskConical,
        PillShape.injection => LucideIcons.syringe,
        PillShape.inhaler => LucideIcons.wind,
        PillShape.sachet => LucideIcons.package,
      };

  @override
  Widget build(BuildContext context) {
    final tint = Color(colorHex);
    final file = photoStore?.resolveSafe(photoRelPath);
    if (file != null) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      return ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.28),
        child: Image.file(
          File(file.path),
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: (size * dpr).round().clamp(48, 512),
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
  String cancelLabel = 'Cancel',
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final p = AppColors.of(ctx);
      return AlertDialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(title, style: Theme.of(ctx).textTheme.titleLarge),
        content: Text(message, style: Theme.of(ctx).textTheme.bodyMedium),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(cancelLabel),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: p.red,
                    foregroundColor: Colors.white,
                  )
                : null,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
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
  bool _holding = false;
  Offset? _downPos;

  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: widget.holdDuration,
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed && _holding) {
        _holding = false;
        _downPos = null;
        HapticFeedback.mediumImpact();
        _ctrl.reset();
        widget.onUnlocked();
      }
    });

  void _cancelHold() {
    if (!_holding && _ctrl.value == 0) return;
    _holding = false;
    _downPos = null;
    if (_ctrl.status != AnimationStatus.completed) {
      _ctrl.reverse();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      onLongPress: widget.onUnlocked,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          _holding = true;
          _downPos = e.position;
          _ctrl.forward(from: 0);
        },
        onPointerMove: (e) {
          final start = _downPos;
          if (_holding && start != null && (e.position - start).distance > 16) {
            _cancelHold();
          }
        },
        onPointerUp: (_) => _cancelHold(),
        onPointerCancel: (_) => _cancelHold(),
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            final p = AppColors.of(context);
            return ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Color.lerp(
                    p.surfaceMuted,
                    p.tealSoft,
                    _ctrl.value,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Color.lerp(
                      p.border,
                      p.teal,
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
                              color: p.tealDark,
                            )
                          : Icon(
                              LucideIcons.lockOpen,
                              size: 15,
                              color: p.inkSecondary,
                            ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.inkSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Press-and-hold Skip button (1.2s fill + haptic buzz) preventing accidental skips.
class HoldToSkipButton extends StatefulWidget {
  const HoldToSkipButton({
    super.key,
    required this.label,
    required this.onCompleted,
    this.shortTapHint,
    this.holdDuration = const Duration(milliseconds: 1200),
  });

  final String label;
  final VoidCallback onCompleted;
  final String? shortTapHint;
  final Duration holdDuration;

  @override
  State<HoldToSkipButton> createState() => _HoldToSkipButtonState();
}

class _HoldToSkipButtonState extends State<HoldToSkipButton>
    with SingleTickerProviderStateMixin {
  bool _holding = false;
  Offset? _downPos;

  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: widget.holdDuration,
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed && _holding) {
        _holding = false;
        _downPos = null;
        HapticFeedback.mediumImpact();
        _ctrl.reset();
        widget.onCompleted();
      }
    });

  void _cancelHold({bool fromPointerUp = false}) {
    final wasHolding = _holding;
    final progress = _ctrl.value;
    if (!wasHolding && progress == 0) return;
    _holding = false;
    _downPos = null;
    if (_ctrl.status != AnimationStatus.completed) {
      _ctrl.reverse();
    }
    if (fromPointerUp && wasHolding && progress < 0.95 && mounted) {
      final hint = widget.shortTapHint;
      if (hint != null && hint.isNotEmpty) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger?.hideCurrentSnackBar();
        messenger?.showSnackBar(
          SnackBar(
            content: Text(hint),
            duration: const Duration(milliseconds: 1800),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      hint: widget.shortTapHint ?? 'Press and hold to skip',
      onLongPress: widget.onCompleted,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          _holding = true;
          _downPos = e.position;
          HapticFeedback.selectionClick();
          _ctrl.forward(from: 0);
        },
        onPointerMove: (e) {
          final start = _downPos;
          if (_holding && start != null && (e.position - start).distance > 16) {
            _cancelHold();
          }
        },
        onPointerUp: (_) => _cancelHold(fromPointerUp: true),
        onPointerCancel: (_) => _cancelHold(),
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            final p = AppColors.of(context);
            return ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Color.lerp(
                        p.borderStrong,
                        p.amber,
                        _ctrl.value,
                      )!,
                    ),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      if (_ctrl.value > 0)
                        Positioned.fill(
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: _ctrl.value,
                            child: Container(
                              color: p.amberSoft,
                            ),
                          ),
                        ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            LucideIcons.skipForward,
                            size: 18,
                            color: Color.lerp(
                              p.inkSecondary,
                              p.amber,
                              _ctrl.value,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              widget.label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Color.lerp(
                                  p.ink,
                                  p.amber,
                                  _ctrl.value,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
