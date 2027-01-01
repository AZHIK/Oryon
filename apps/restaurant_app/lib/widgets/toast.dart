import 'dart:async';

import 'package:flutter/material.dart';

import '../constants/app_durations.dart';
import '../constants/app_strings.dart';
import '../theme/app_theme.dart';
import '../theme/breakpoints.dart';

/// What a toast is telling the person. Picks its colour, icon, title and how
/// long it stays.
enum ToastType {
  /// The thing they asked for happened.
  success,

  /// Worth knowing; nothing is wrong and nothing is needed.
  info,

  /// It partly worked, or something must be put right first.
  warning,

  /// It failed.
  danger,
}

@immutable
class ToastAction {
  const ToastAction({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;
}

/// Short messages about something that just happened.
///
/// The app's only transient alert; do not use `SnackBar`. Needs no context, so
/// it is safe after an `await` or once a dialog has closed, and it shows above
/// open dialogs. Every toast goes away by itself.
abstract final class Toast {
  static final _queue = _ToastQueue();

  static void success(String message, {ToastAction? action, String? detail}) =>
      show(ToastType.success, message, action: action, detail: detail);

  static void info(String message, {ToastAction? action, String? detail}) =>
      show(ToastType.info, message, action: action, detail: detail);

  static void warning(String message, {ToastAction? action, String? detail}) =>
      show(ToastType.warning, message, action: action, detail: detail);

  static void danger(String message, {ToastAction? action, String? detail}) =>
      show(ToastType.danger, message, action: action, detail: detail);

  /// For when the type depends on the outcome.
  static void show(
    ToastType type,
    String message, {
    ToastAction? action,

    /// A second, quieter line, such as the path of a saved file.
    String? detail,
  }) => _queue.add(
    _ToastEntry(type: type, message: message, action: action, detail: detail),
  );
}

class _ToastEntry {
  _ToastEntry({
    required this.type,
    required this.message,
    this.action,
    this.detail,
  });

  final ToastType type;
  final String message;
  final ToastAction? action;
  final String? detail;

  /// Worse news and anything to press or read twice stays longer.
  Duration get duration => action != null || detail != null
      ? AppDurations.toastWithAction
      : switch (type) {
          ToastType.success => AppDurations.toastSuccess,
          ToastType.info => AppDurations.toastInfo,
          ToastType.warning => AppDurations.toastWarning,
          ToastType.danger => AppDurations.toastDanger,
        };
}

class _ToastQueue extends ChangeNotifier {
  /// Enough to see a burst; older ones are dropped.
  static const _max = 3;

  final List<_ToastEntry> entries = [];

  void add(_ToastEntry entry) {
    // Nothing is on screen to show it, and keeping it would surface it later
    // out of context.
    if (!hasListeners) return;
    // The same message again restarts it instead of stacking a copy.
    entries.removeWhere(
      (e) => e.type == entry.type && e.message == entry.message,
    );
    entries.add(entry);
    if (entries.length > _max) entries.removeAt(0);
    notifyListeners();
  }

  void remove(_ToastEntry entry) {
    if (entries.remove(entry)) notifyListeners();
  }
}

/// Draws toasts over [child]. Mounted once, around the whole app.
///
/// Phones: full width across the top, clear of the cart bar and the thumb.
/// Tablets: top centre. Computers: top right, under the top bar. Never at the
/// bottom, where the charge button is.
class ToastHost extends StatefulWidget {
  const ToastHost({super.key, required this.child});

  final Widget child;

  @override
  State<ToastHost> createState() => _ToastHostState();
}

class _ToastHostState extends State<ToastHost> {
  static const _topBarClearance = 72.0;
  static const _width = 400.0;

  @override
  void initState() {
    super.initState();
    Toast._queue.addListener(_changed);
  }

  @override
  void dispose() {
    Toast._queue.removeListener(_changed);
    Toast._queue.entries.clear();
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final form = context.formFactor;
    final all = Toast._queue.entries;
    // Two on a phone, so a sale going through cannot hide that its receipt
    // failed to print.
    final shown = form.isMobile && all.length > 2
        ? all.sublist(all.length - 2)
        : all;
    final safe = MediaQuery.paddingOf(context);

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned(
          top: safe.top + (form.isMobile ? Insets.sm : _topBarClearance),
          left: safe.left + Insets.md,
          right: safe.right + (form.isDesktop ? Insets.xl : Insets.md),
          child: Align(
            alignment: form.isDesktop ? Alignment.topRight : Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: form.isMobile ? double.infinity : _width,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in shown)
                    _ToastCard(
                      key: ObjectKey(entry),
                      entry: entry,
                      // Slides in from the edge it sits against.
                      from: form.isDesktop
                          ? const Offset(0.3, 0)
                          : const Offset(0, -0.6),
                      swipe: form.isMobile
                          ? DismissDirection.up
                          : DismissDirection.horizontal,
                      onGone: () => Toast._queue.remove(entry),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ToastCard extends StatefulWidget {
  const _ToastCard({
    super.key,
    required this.entry,
    required this.from,
    required this.swipe,
    required this.onGone,
  });

  final _ToastEntry entry;
  final Offset from;
  final DismissDirection swipe;
  final VoidCallback onGone;

  @override
  State<_ToastCard> createState() => _ToastCardState();
}

class _ToastCardState extends State<_ToastCard>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: AppDurations.toastMotion,
  );
  late final _curve = CurvedAnimation(
    parent: _motion,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _motion.forward();
    _startTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _curve.dispose();
    _motion.dispose();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer(widget.entry.duration, _close);
  }

  Future<void> _close() async {
    _timer?.cancel();
    await _motion.reverse().orCancel.catchError((_) {});
    if (mounted) widget.onGone();
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final semantic = context.semantic;
    final colors = context.colors;

    final (tone, background, icon, title) = switch (entry.type) {
      ToastType.success => (
        semantic.success,
        semantic.successContainer,
        Icons.check_rounded,
        AppStrings.toastSuccess,
      ),
      ToastType.info => (
        semantic.info,
        semantic.infoContainer,
        Icons.info_outline_rounded,
        AppStrings.toastInfo,
      ),
      ToastType.warning => (
        semantic.warning,
        semantic.warningContainer,
        Icons.warning_amber_rounded,
        AppStrings.toastWarning,
      ),
      ToastType.danger => (
        semantic.danger,
        semantic.dangerContainer,
        Icons.error_outline_rounded,
        AppStrings.toastDanger,
      ),
    };

    final card = Semantics(
      container: true,
      liveRegion: true,
      child: Material(
        color: background,
        elevation: 6,
        shadowColor: Colors.black38,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: Radii.card,
          side: BorderSide(color: tone.withValues(alpha: 0.35)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(Insets.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 36,
                width: 36,
                decoration: BoxDecoration(
                  color: tone,
                  borderRadius: Radii.card,
                ),
                // The surface colour reads on every tone in both themes.
                child: Icon(icon, size: 20, color: colors.surface),
              ),
              const SizedBox(width: Insets.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: context.text.titleSmall?.copyWith(
                        color: tone,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      entry.message,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyMedium?.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                    if (entry.detail case final detail?) ...[
                      const SizedBox(height: Insets.xs),
                      Text(
                        detail,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (entry.action case final action?)
                      Padding(
                        padding: const EdgeInsets.only(top: Insets.sm),
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: tone,
                            foregroundColor: colors.surface,
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(
                              horizontal: Insets.lg,
                            ),
                          ),
                          onPressed: () {
                            _close();
                            action.onPressed();
                          },
                          child: Text(action.label),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: Insets.xs),
              // No tooltip: this sits above the navigator, so there is no
              // overlay for one to open in.
              Semantics(
                button: true,
                label: AppStrings.close,
                child: InkWell(
                  onTap: _close,
                  borderRadius: Radii.card,
                  child: Padding(
                    padding: const EdgeInsets.all(Insets.sm),
                    child: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: Insets.sm),
      child: FadeTransition(
        opacity: _curve,
        child: SlideTransition(
          position: Tween(
            begin: widget.from,
            end: Offset.zero,
          ).animate(_curve),
          // Held open while the mouse is on it, so it can be read in peace.
          child: MouseRegion(
            onEnter: (_) => _timer?.cancel(),
            onExit: (_) => _startTimer(),
            child: Dismissible(
              key: ObjectKey(entry),
              direction: widget.swipe,
              onDismissed: (_) => widget.onGone(),
              child: card,
            ),
          ),
        ),
      ),
    );
  }
}
