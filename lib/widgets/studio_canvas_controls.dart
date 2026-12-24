import 'package:flutter/material.dart';

/// Shared pinch-only zoom viewport supporting 20% to 800% zoom with a
/// generous pan boundary and a floating reset chip whenever scale != 1.0x.
class PinchZoomViewport extends StatefulWidget {
  final Widget child;
  final double minScale;
  final double maxScale;
  final bool panEnabled;
  final bool scaleEnabled;
  final EdgeInsets boundaryMargin;
  final TransformationController? controller;
  final ValueChanged<double>? onScaleChanged;
  final Color accentColor;
  final bool showResetChip;
  final double resetChipTopOffset;
  final double resetChipRightOffset;
  final bool enableDoubleTapToggle;

  const PinchZoomViewport({
    super.key,
    required this.child,
    this.minScale = 0.2,
    this.maxScale = 8.0,
    this.panEnabled = true,
    this.scaleEnabled = true,
    this.boundaryMargin = const EdgeInsets.all(2400),
    this.controller,
    this.onScaleChanged,
    this.accentColor = const Color(0xFF059669),
    this.showResetChip = true,
    this.resetChipTopOffset = 10,
    this.resetChipRightOffset = 10,
    this.enableDoubleTapToggle = false,
  });

  @override
  State<PinchZoomViewport> createState() => _PinchZoomViewportState();
}

class _PinchZoomViewportState extends State<PinchZoomViewport>
    with SingleTickerProviderStateMixin {
  late TransformationController _controller;
  bool _ownsController = false;
  late AnimationController _resetAnim;
  Animation<Matrix4>? _matrixAnim;
  double _currentScale = 1.0;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      _controller = widget.controller!;
      _ownsController = false;
    } else {
      _controller = TransformationController();
      _ownsController = true;
    }
    _currentScale = _controller.value.getMaxScaleOnAxis();
    _controller.addListener(_handleTransformChanged);

    _resetAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    )..addListener(() {
        final anim = _matrixAnim;
        if (anim != null) {
          _controller.value = anim.value;
        }
      });
  }

  @override
  void didUpdateWidget(covariant PinchZoomViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _controller.removeListener(_handleTransformChanged);
      if (_ownsController) {
        _controller.dispose();
      }
      if (widget.controller != null) {
        _controller = widget.controller!;
        _ownsController = false;
      } else {
        _controller = TransformationController();
        _ownsController = true;
      }
      _currentScale = _controller.value.getMaxScaleOnAxis();
      _controller.addListener(_handleTransformChanged);
    }
  }

  @override
  void dispose() {
    _resetAnim.dispose();
    _controller.removeListener(_handleTransformChanged);
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  void _handleTransformChanged() {
    final s = _controller.value.getMaxScaleOnAxis();
    if ((s - _currentScale).abs() > 0.005) {
      setState(() => _currentScale = s);
      widget.onScaleChanged?.call(s);
    }
  }

  void _animateTo(Matrix4 target) {
    _matrixAnim = Matrix4Tween(
      begin: _controller.value.clone(),
      end: target,
    ).animate(CurvedAnimation(parent: _resetAnim, curve: Curves.easeOutCubic));
    _resetAnim.forward(from: 0);
  }

  void resetZoom() {
    _animateTo(Matrix4.identity());
  }

  void _handleDoubleTap() {
    if (!widget.enableDoubleTapToggle) return;
    if ((_currentScale - 1.0).abs() > 0.12) {
      resetZoom();
    } else {
      final zoomed = Matrix4.diagonal3Values(2.0, 2.0, 1.0);
      _animateTo(zoomed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isModified = (_currentScale - 1.0).abs() > 0.03;
    final pct = (_currentScale * 100).round();

    Widget viewer = InteractiveViewer(
      transformationController: _controller,
      minScale: widget.minScale,
      maxScale: widget.maxScale,
      panEnabled: widget.panEnabled,
      scaleEnabled: widget.scaleEnabled,
      constrained: true,
      boundaryMargin: widget.boundaryMargin,
      clipBehavior: Clip.none,
      child: widget.child,
    );

    if (widget.enableDoubleTapToggle) {
      viewer = GestureDetector(
        onDoubleTap: _handleDoubleTap,
        behavior: HitTestBehavior.translucent,
        child: viewer,
      );
    }

    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned.fill(child: viewer),
        if (widget.showResetChip && isModified)
          Positioned(
            top: widget.resetChipTopOffset,
            right: widget.resetChipRightOffset,
            child: Material(
              color: const Color(0xE6111827),
              borderRadius: BorderRadius.circular(20),
              elevation: 3,
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: resetZoom,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$pct%',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 5),
                      Icon(
                        Icons.restart_alt_rounded,
                        size: 15,
                        color: widget.accentColor == Colors.black
                            ? Colors.white
                            : Colors.white70,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Compact floating reset chip for screens that already host their own
/// InteractiveViewer controller (e.g., PDF Reader & Image Editor).
class ZoomResetChip extends StatelessWidget {
  final double scale;
  final VoidCallback onReset;
  final Color? backgroundColor;
  final Color? foregroundColor;

  const ZoomResetChip({
    super.key,
    required this.scale,
    required this.onReset,
    this.backgroundColor,
    this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    if ((scale - 1.0).abs() <= 0.03) return const SizedBox.shrink();
    final pct = (scale * 100).round();
    final bg = backgroundColor ?? const Color(0xE6111827);
    final fg = foregroundColor ?? Colors.white;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(20),
      elevation: 3,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onReset,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$pct%',
                style: TextStyle(
                  color: fg,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.restart_alt_rounded, size: 15, color: fg),
            ],
          ),
        ),
      ),
    );
  }
}

/// Unified layer descriptor shared across PDF, Word, Excel, PowerPoint, and Image.
class StudioLayerEntry {
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final bool isHidden;
  final bool isLocked;
  final bool isSelected;
  final bool canReorder;
  final bool canDelete;
  final bool canHide;
  final bool canLock;
  final Color? iconColor;

  const StudioLayerEntry({
    required this.id,
    required this.title,
    this.subtitle = '',
    required this.icon,
    this.isHidden = false,
    this.isLocked = false,
    this.isSelected = false,
    this.canReorder = true,
    this.canDelete = true,
    this.canHide = true,
    this.canLock = true,
    this.iconColor,
  });
}

/// Opens a crisp, consistent bottom sheet to Select, Hide/Show, Lock/Unlock,
/// Reorder, and Delete layers across all five studios.
Future<void> showUnifiedLayersSheet(
  BuildContext context, {
  required String title,
  required Color accent,
  required List<StudioLayerEntry> entries,
  required void Function(String id) onSelect,
  required void Function(String id) onToggleHide,
  required void Function(String id) onToggleLock,
  void Function(String id)? onMoveUp,
  void Function(String id)? onMoveDown,
  void Function(String id)? onDelete,
  Widget? headerWidget,
  String emptyMessage = 'No layers on this page yet.',
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) {
      final maxH = MediaQuery.of(ctx).size.height * 0.72;
      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFD1D5DB),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
                    child: Row(
                      children: [
                        Icon(Icons.layers_rounded, color: accent, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF111827),
                            ),
                          ),
                        ),
                        Text(
                          '${entries.length}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF6B7280),
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 20),
                          onPressed: () => Navigator.of(ctx).pop(),
                          tooltip: 'Close',
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFFE5E7EB)),
                  if (headerWidget != null) ...[
                    headerWidget,
                    const Divider(height: 1, color: Color(0xFFE5E7EB)),
                  ],
                  if (entries.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 36,
                        horizontal: 20,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.layers_clear_outlined,
                            size: 36,
                            color: Color(0xFF9CA3AF),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            emptyMessage,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13.5,
                              color: Color(0xFF6B7280),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        itemCount: entries.length,
                        separatorBuilder: (_, __) => const Divider(
                          height: 1,
                          indent: 52,
                          color: Color(0xFFF3F4F6),
                        ),
                        itemBuilder: (_, i) {
                          final e = entries[i];
                          final rowBg = e.isSelected
                              ? accent.withValues(alpha: 0.08)
                              : Colors.transparent;
                          final muted = e.isHidden ? 0.48 : 1.0;

                          return InkWell(
                            onTap: () {
                              Navigator.of(ctx).pop();
                              onSelect(e.id);
                            },
                            child: Container(
                              color: rowBg,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  Opacity(
                                    opacity: muted,
                                    child: Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: e.isSelected
                                            ? accent.withValues(alpha: 0.14)
                                            : const Color(0xFFF3F4F6),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Icon(
                                        e.icon,
                                        size: 18,
                                        color: e.iconColor ??
                                            (e.isSelected
                                                ? accent
                                                : const Color(0xFF374151)),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Opacity(
                                      opacity: muted,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            e.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: e.isSelected
                                                  ? FontWeight.w700
                                                  : FontWeight.w600,
                                              color: const Color(0xFF111827),
                                              decoration: e.isHidden
                                                  ? TextDecoration.lineThrough
                                                  : null,
                                            ),
                                          ),
                                          if (e.subtitle.isNotEmpty)
                                            Text(
                                              e.subtitle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                color: Color(0xFF6B7280),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (e.canHide)
                                    _LayerIconBtn(
                                      icon: e.isHidden
                                          ? Icons.visibility_off_rounded
                                          : Icons.visibility_rounded,
                                      color: e.isHidden
                                          ? const Color(0xFF9CA3AF)
                                          : const Color(0xFF374151),
                                      tooltip: e.isHidden ? 'Show' : 'Hide',
                                      onTap: () {
                                        onToggleHide(e.id);
                                        Navigator.of(ctx).pop();
                                      },
                                    ),
                                  if (e.canLock)
                                    _LayerIconBtn(
                                      icon: e.isLocked
                                          ? Icons.lock_rounded
                                          : Icons.lock_open_rounded,
                                      color: e.isLocked
                                          ? const Color(0xFFD97706)
                                          : const Color(0xFF6B7280),
                                      tooltip: e.isLocked ? 'Unlock' : 'Lock',
                                      onTap: () {
                                        onToggleLock(e.id);
                                        Navigator.of(ctx).pop();
                                      },
                                    ),
                                  if (e.canReorder && onMoveUp != null && i > 0)
                                    _LayerIconBtn(
                                      icon: Icons.arrow_upward_rounded,
                                      color: const Color(0xFF4B5563),
                                      tooltip: 'Move up',
                                      onTap: () {
                                        onMoveUp(e.id);
                                        Navigator.of(ctx).pop();
                                      },
                                    ),
                                  if (e.canReorder &&
                                      onMoveDown != null &&
                                      i < entries.length - 1)
                                    _LayerIconBtn(
                                      icon: Icons.arrow_downward_rounded,
                                      color: const Color(0xFF4B5563),
                                      tooltip: 'Move down',
                                      onTap: () {
                                        onMoveDown(e.id);
                                        Navigator.of(ctx).pop();
                                      },
                                    ),
                                  if (e.canDelete && onDelete != null)
                                    _LayerIconBtn(
                                      icon: Icons.delete_outline_rounded,
                                      color: e.isLocked
                                          ? const Color(0xFFD1D5DB)
                                          : const Color(0xFFDC2626),
                                      tooltip: 'Delete',
                                      onTap: () {
                                        Navigator.of(ctx).pop();
                                        onDelete(e.id);
                                      },
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
    },
  );
}

class _LayerIconBtn extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;

  const _LayerIconBtn({
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: 18, color: color),
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
      padding: EdgeInsets.zero,
      onPressed: onTap,
    );
  }
}
