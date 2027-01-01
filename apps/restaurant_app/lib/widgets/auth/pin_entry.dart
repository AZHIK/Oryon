import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_theme.dart';
import '../../theme/breakpoints.dart';
import 'pin_keypad.dart';
import 'shake.dart';

/// Enters a PIN the way the device expects: typed into a field on a computer,
/// tapped on the on-screen keypad on a phone or tablet.
///
/// Decided by platform, not window width: a narrow window on a PC still has a
/// keyboard, and a wide tablet still does not.
class PinEntry extends StatelessWidget {
  const PinEntry({
    super.key,
    required this.length,
    required this.value,
    required this.onChanged,
    required this.status,
    this.indicatorKey,
    this.error = false,
    this.success = false,
    this.shakeToken = 0,
  });

  final int length;

  /// What has been entered so far. Owned by the screen, which clears it after
  /// a rejected PIN.
  final String value;
  final ValueChanged<String> onChanged;

  /// Message shown under the dots or field.
  final Widget? status;

  /// Key for the dots, or for the field that replaces them on a computer.
  final Key? indicatorKey;

  final bool error;
  final bool success;
  final int shakeToken;

  static bool get usesKeyboard => switch (defaultTargetPlatform) {
    TargetPlatform.windows ||
    TargetPlatform.macOS ||
    TargetPlatform.linux => true,
    _ => false,
  };

  @override
  Widget build(BuildContext context) {
    // A complete PIN is being checked; nothing more may be added to it.
    final open = !success && value.length < length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (usesKeyboard)
          _PinField(
            key: indicatorKey,
            length: length,
            value: value,
            readOnly: !open,
            onChanged: onChanged,
            error: error,
            success: success,
            shakeToken: shakeToken,
          )
        else
          PinDots(
            key: indicatorKey,
            length: length,
            filled: value.length,
            error: error,
            success: success,
            shakeToken: shakeToken,
          ),
        const SizedBox(height: Insets.md),
        // Reserved whether or not there is a message, so nothing below jumps
        // when an error clears.
        SizedBox(height: 34, child: Center(child: status)),
        if (!usesKeyboard) ...[
          const SizedBox(height: Insets.sm),
          PinKeypad(
            enabled: !success,
            onDigit: (digit) {
              if (open) onChanged(value + digit);
            },
            onBackspace: () {
              if (open && value.isNotEmpty) {
                onChanged(value.substring(0, value.length - 1));
              }
            },
          ),
        ],
      ],
    );
  }
}

class _PinField extends StatefulWidget {
  const _PinField({
    super.key,
    required this.length,
    required this.value,
    required this.readOnly,
    required this.onChanged,
    required this.error,
    required this.success,
    required this.shakeToken,
  });

  final int length;
  final String value;
  final bool readOnly;
  final ValueChanged<String> onChanged;
  final bool error;
  final bool success;
  final int shakeToken;

  @override
  State<_PinField> createState() => _PinFieldState();
}

class _PinFieldState extends State<_PinField> {
  late final _controller = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(_PinField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The screen cleared the PIN, after a rejection or between two passes.
    if (widget.value != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tone = widget.success
        ? context.semantic.success
        : widget.error
        ? context.semantic.danger
        : null;
    final border = tone == null
        ? null
        : OutlineInputBorder(
            borderRadius: Radii.card,
            borderSide: BorderSide(color: tone, width: 1.5),
          );

    return Shake(
      token: widget.shakeToken,
      child: TextField(
        controller: _controller,
        autofocus: true,
        // Read-only rather than disabled: disabling would drop the focus, and
        // the next attempt would need a click before typing.
        readOnly: widget.readOnly,
        obscureText: true,
        enableSuggestions: false,
        autocorrect: false,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(widget.length),
        ],
        textAlign: TextAlign.center,
        style: context.text.headlineSmall?.copyWith(letterSpacing: 10),
        decoration: InputDecoration(
          enabledBorder: border,
          focusedBorder: border,
        ),
        onChanged: widget.onChanged,
      ),
    );
  }
}
