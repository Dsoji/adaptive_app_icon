import 'package:flutter/material.dart';

import '../adaptive_app_icon_api.dart';
import '../generated/messages.g.dart' show AndroidApplyMode;
import '../models/app_icon_asset.dart';

/// Signature for [IconGallery.itemBuilder], letting you fully restyle a tile
/// without forking the widget.
///
/// [selected] is whether this tile is the active icon; call [onTap] to select
/// it (this runs the same optimistic-update-with-rollback flow as the default
/// tile).
typedef IconGalleryItemBuilder =
    Widget Function(
      BuildContext context,
      AppIconAsset icon,
      bool selected,
      VoidCallback onTap,
    );

/// A drop-in grid for picking an app icon.
///
/// Renders each variant's preview thumbnail, highlights the active one with a
/// checkmark, and on tap performs an **optimistic** switch: the selection moves
/// immediately, then rolls back if [DynamicAppIcon.setIcon] throws (e.g. the
/// user cancels iOS's confirmation alert).
///
/// ```dart
/// FutureBuilder<String?>(
///   future: DynamicAppIcon.getCachedIcon(),
///   builder: (context, snap) => IconGallery(
///     icons: DynamicAppIcon.icons,
///     initialSelectedName: snap.data,
///   ),
/// )
/// ```
class IconGallery extends StatefulWidget {
  const IconGallery({
    super.key,
    required this.icons,
    this.initialSelectedName,
    this.onChanged,
    this.onError,
    this.confirmChange,
    this.androidApplyMode = AndroidApplyMode.whenBackgrounded,
    this.itemBuilder,
    this.gridDelegate = const SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 3,
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 0.82,
    ),
    this.padding = const EdgeInsets.all(16),
    this.previewAssetPackage,
    this.shrinkWrap = false,
    this.physics,
  });

  /// The icon variants to display (typically `DynamicAppIcon.icons`).
  final List<AppIconAsset> icons;

  /// Name of the initially-selected icon. Pass the value from
  /// [DynamicAppIcon.getCachedIcon] to avoid a default→actual flash on cold
  /// start. When null, the configured default icon is highlighted.
  final String? initialSelectedName;

  /// Called after a switch succeeds, with the now-active icon.
  final ValueChanged<AppIconAsset>? onChanged;

  /// Called if a switch fails (after the selection has rolled back).
  final void Function(AppIconAsset icon, Object error, StackTrace stackTrace)?
  onError;

  /// Optional gate run before a switch. Return `false` to cancel it (no
  /// selection change). Use this to show a confirmation dialog — e.g. on
  /// Android, to warn that the app will close and must be reopened.
  final Future<bool> Function(AppIconAsset icon)? confirmChange;

  /// Android-only: when the launcher change is applied. Defaults to
  /// [AndroidApplyMode.whenBackgrounded] so the app never visibly closes.
  final AndroidApplyMode androidApplyMode;

  /// Optional override to fully restyle each tile.
  final IconGalleryItemBuilder? itemBuilder;

  /// Controls grid layout. Defaults to a 3-column grid.
  final SliverGridDelegate gridDelegate;

  /// Padding around the grid.
  final EdgeInsetsGeometry padding;

  /// The package that owns the preview assets, if they ship inside a package
  /// rather than the app (passed to [Image.asset]'s `package`).
  final String? previewAssetPackage;

  /// Whether the grid should shrink-wrap its content (useful when nesting
  /// inside a scroll view).
  final bool shrinkWrap;

  /// Scroll physics for the grid.
  final ScrollPhysics? physics;

  @override
  State<IconGallery> createState() => _IconGalleryState();
}

class _IconGalleryState extends State<IconGallery> {
  late String? _selectedName = _seedSelection();

  String? _seedSelection() =>
      widget.initialSelectedName ??
      DynamicAppIcon.defaultIconName ??
      (widget.icons.isNotEmpty ? widget.icons.first.name : null);

  @override
  void didUpdateWidget(IconGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSelectedName != widget.initialSelectedName) {
      _selectedName = _seedSelection();
    }
  }

  Future<void> _select(AppIconAsset icon) async {
    if (icon.name == _selectedName) return;

    // Let the host confirm/deny first (e.g. an "app will close" dialog).
    final confirm = widget.confirmChange;
    if (confirm != null) {
      final proceed = await confirm(icon);
      if (!proceed || !mounted) return;
    }

    final previous = _selectedName;
    // Optimistic update.
    setState(() => _selectedName = icon.name);

    // DynamicAppIcon.setIcon normalizes the default name to the primary icon,
    // so passing icon.name here is correct for every variant.
    try {
      await DynamicAppIcon.setIcon(
        icon.name,
        androidApplyMode: widget.androidApplyMode,
      );
      widget.onChanged?.call(icon);
    } catch (error, stackTrace) {
      if (mounted) {
        setState(() => _selectedName = previous); // roll back
      }
      widget.onError?.call(icon, error, stackTrace);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: widget.padding,
      gridDelegate: widget.gridDelegate,
      shrinkWrap: widget.shrinkWrap,
      physics: widget.physics,
      itemCount: widget.icons.length,
      itemBuilder: (context, index) {
        final icon = widget.icons[index];
        final selected = icon.name == _selectedName;
        void onTap() => _select(icon);
        if (widget.itemBuilder != null) {
          return widget.itemBuilder!(context, icon, selected, onTap);
        }
        return _IconTile(
          icon: icon,
          selected: selected,
          onTap: onTap,
          previewAssetPackage: widget.previewAssetPackage,
        );
      },
    );
  }
}

/// The default tile: preview thumbnail, label, and a checkmark when selected.
class _IconTile extends StatelessWidget {
  const _IconTile({
    required this.icon,
    required this.selected,
    required this.onTap,
    required this.previewAssetPackage,
  });

  final AppIconAsset icon;
  final bool selected;
  final VoidCallback onTap;
  final String? previewAssetPackage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final highlight = theme.colorScheme.primary;

    return Semantics(
      button: true,
      selected: selected,
      label: icon.label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(
              child: AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: selected ? highlight : theme.dividerColor,
                          width: selected ? 3 : 1,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Image.asset(
                          icon.previewAssetPath,
                          package: previewAssetPackage,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stack) => ColoredBox(
                            color: theme.colorScheme.surfaceContainerHighest,
                            child: Icon(
                              Icons.broken_image_outlined,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (selected)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: highlight,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: theme.colorScheme.onPrimary,
                              width: 2,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: Icon(
                              Icons.check,
                              size: 16,
                              color: theme.colorScheme.onPrimary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              icon.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? highlight : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
