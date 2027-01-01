import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/menu_item.dart';
import '../../constants/app_strings.dart';
import '../../providers/cart_provider.dart';
import '../../constants/app_durations.dart';
import '../../theme/app_theme.dart';
import '../../theme/breakpoints.dart';
import '../../utils/formatters.dart';
import '../item_photo.dart';

/// A tappable menu tile in the POS grid.
///
/// Watches only its own line via [cartQuantityProvider], so adding one item
/// rebuilds one card rather than the whole grid.
class MenuItemCard extends ConsumerWidget {
  const MenuItemCard({super.key, required this.item});

  final MenuItem item;

  /// Artwork is this much wider than it is tall.
  static const double _artworkAspect = 1.5;

  /// The name/price block below the artwork. Fixed so the grid can hand each
  /// tile an exact height and no card can overflow its cell.
  static const double _captionHeight = 72;

  /// Height a card needs at [cardWidth]. Used to compute the grid's
  /// `mainAxisExtent` instead of guessing a `childAspectRatio`.
  static double heightFor(double cardWidth) =>
      cardWidth / _artworkAspect + _captionHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final quantity = ref.watch(cartQuantityProvider(item.id));
    final inCart = quantity > 0;
    final available = item.isAvailable;

    return _Pressable(
      enabled: available,
      child: Material(
        color: colors.surfaceContainerLowest,
        clipBehavior: Clip.antiAlias,
        elevation: inCart ? 0.5 : 0,
        shadowColor: inCart ? colors.primary : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: Radii.card,
          side: BorderSide(
            color: inCart ? colors.primary : context.semantic.hairline,
            width: inCart ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: available
              ? () => ref.read(cartProvider.notifier).add(item)
              : null,
          child: Opacity(
            opacity: available ? 1 : 0.45,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _Artwork(
                    item: item,
                    quantity: quantity,
                    available: available,
                  ),
                ),
                SizedBox(
                  height: _captionHeight,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Insets.sm,
                      vertical: 6,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            item.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              height: 1.25,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          Fmt.money(item.price),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.text.moneySmall.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork({
    required this.item,
    required this.quantity,
    required this.available,
  });

  final MenuItem item;
  final int quantity;
  final bool available;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Emoji stands in for photography when the item has no photo;
        // scaling it off the box keeps the tile looking deliberate at
        // every column count.
        final glyph = (constraints.maxHeight * 0.48).clamp(20.0, 44.0);
        final hasImage = item.image?.bytes != null ||
            (item.imageUrl != null && item.linkedInventoryItemId != null);

        return Container(
          decoration: BoxDecoration(
            color: hasImage ? colors.surfaceContainerHigh : colors.surfaceContainerHighest,
            borderRadius: Radii.card,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Align(
                alignment: Alignment.center,
                child: ItemPhoto(
                  emoji: item.emoji,
                  emojiSize: glyph,
                  bytes: item.image?.bytes,
                  imageUrl: item.imageUrl,
                  catalogItemId: item.linkedInventoryItemId,
                ),
              ),
              if (!available)
                Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.semantic.dangerContainer,
                      borderRadius: BorderRadius.circular(Radii.base),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Insets.sm,
                        vertical: Insets.xs,
                      ),
                      child: Text(
                        AppStrings.soldOutBadge,
                        style: context.text.eyebrow.copyWith(
                          color: context.semantic.danger,
                        ),
                      ),
                    ),
                  ),
                ),
              if (quantity > 0)
                Positioned(
                  top: Insets.sm,
                  right: Insets.sm,
                  child: _QuantityBadge(quantity: quantity),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _QuantityBadge extends StatelessWidget {
  const _QuantityBadge({required this.quantity});

  final int quantity;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    // Keyed on the value so each change replays the pop — cheap confirmation
    // that a tap landed without waiting to read the panel.
    return TweenAnimationBuilder<double>(
      key: ValueKey(quantity),
      tween: Tween(begin: 0.7, end: 1),
      duration: AppDurations.quick,
      curve: Curves.easeOutBack,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: Container(
        constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: colors.primary,
          borderRadius: BorderRadius.circular(Radii.base),
        ),
        alignment: Alignment.center,
        child: Text(
          AppStrings.quantityBadge(quantity),
          style: context.text.labelLarge?.copyWith(color: colors.onPrimary),
        ),
      ),
    );
  }
}

/// Tap-scale micro-interaction. Local animation state only — nothing here
/// belongs in Riverpod.
class _Pressable extends StatefulWidget {
  const _Pressable({required this.child, required this.enabled});

  final Widget child;
  final bool enabled;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _pressed = false;

  void _set(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;

    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1,
        duration: AppDurations.micro,
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
