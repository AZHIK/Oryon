import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/auth_dtos.dart';
import '../../auth/identity_service_api.dart';
import '../../constants/app_strings.dart';
import '../../providers/auth_provider.dart';
import '../../theme/app_theme.dart';
import '../../theme/breakpoints.dart';
import '../../utils/dialog_helper.dart';
import '../../utils/email_validation.dart';
import '../../utils/phone_validation.dart';

/// The signed-in user's own email/phone and whether each is verified.
///
/// Only a verified one can be used to sign in, so this is read from the
/// server rather than from the staff list, which does not carry the flags.
final myIdentifiersProvider =
    FutureProvider.autoDispose<OnboardingStatusOutput>((ref) {
      final api = IdentityServiceApi(dio: ref.watch(identityServiceDioProvider));
      return api.getMyIdentifiers();
    });

/// Shows whether an email/phone is verified, with the action that moves it
/// forward: add it, correct it, or confirm it with a code.
class IdentifierStatus extends ConsumerWidget {
  const IdentifierStatus({
    super.key,
    required this.kind,
    required this.onSaved,
  });

  final IdentifierKind kind;

  /// Called with the new value after it is saved, so the field can show it.
  final ValueChanged<String> onSaved;

  static Key addKey(IdentifierKind kind) => Key('identifier.${kind.name}.add');
  static Key verifyKey(IdentifierKind kind) =>
      Key('identifier.${kind.name}.verify');
  static const inputKey = Key('identifier.input');
  static const submitKey = Key('identifier.submit');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(myIdentifiersProvider).valueOrNull;
    // Loading or offline: say nothing rather than claim a wrong status.
    if (me == null) return const SizedBox.shrink();

    final value = me.valueOf(kind);
    final verified = value != null && me.isVerified(kind);
    final small = context.text.bodySmall;

    return Padding(
      padding: const EdgeInsets.only(top: Insets.sm),
      child: Wrap(
        spacing: Insets.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (verified) ...[
            Icon(
              Icons.verified_outlined,
              size: 16,
              color: context.colors.primary,
            ),
            Text(AppStrings.identifierVerified, style: small),
          ] else if (value != null) ...[
            Text(AppStrings.identifierNotVerified, style: small),
            TextButton(
              key: verifyKey(kind),
              onPressed: () => _verify(context, ref),
              child: Text(AppStrings.identifierVerify),
            ),
          ],
          if (!verified)
            TextButton(
              key: addKey(kind),
              onPressed: () => _edit(context, ref, me),
              child: Text(
                value == null
                    ? AppStrings.identifierAdd
                    : AppStrings.identifierEdit,
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    OnboardingStatusOutput me,
  ) async {
    final isEmail = kind == IdentifierKind.email;
    final api = IdentityServiceApi(dio: ref.read(identityServiceDioProvider));
    final saved = await showAppDialog<String>(
      context: context,
      builder: (_) => _InputDialog(
        title: isEmail ? AppStrings.emailField3 : AppStrings.phoneField3,
        body: AppStrings.identifierAddBody,
        hint: isEmail ? AppStrings.emailExample : AppStrings.phoneExample,
        action: AppStrings.identifierSave,
        keyboardType: isEmail
            ? TextInputType.emailAddress
            : TextInputType.phone,
        validate: (text) {
          if (isEmail) {
            return isValidEmailFormat(text) ? null : AppStrings.invalidEmail;
          }
          return isValidTanzanianPhoneInput(text) ? null : tanzanianPhoneHint;
        },
        onSubmit: (text) async {
          final value = isEmail
              ? text
              : '+255${normalizeTanzanianPhoneDigits(text)}';
          await api.updateProfile(
            input: UpdateProfileInput(
              fullName: me.fullName,
              email: isEmail ? value : null,
              phone: isEmail ? null : value,
            ),
          );
          return value;
        },
      ),
    );
    if (saved == null) return;
    onSaved(saved);
    ref.invalidate(myIdentifiersProvider);
  }

  Future<void> _verify(BuildContext context, WidgetRef ref) async {
    final api = IdentityServiceApi(dio: ref.read(identityServiceDioProvider));
    final messenger = ScaffoldMessenger.of(context);
    try {
      await api.requestIdentifierVerification(kind);
    } on AuthException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    if (!context.mounted) return;

    final done = await showAppDialog<String>(
      context: context,
      builder: (_) => _InputDialog(
        title: AppStrings.identifierVerify,
        body: kind == IdentifierKind.email
            ? AppStrings.identifierCodeSentEmail
            : AppStrings.identifierCodeSentPhone,
        hint: '123456',
        action: AppStrings.identifierVerify,
        keyboardType: TextInputType.number,
        validate: (text) => RegExp(r'^\d{6}$').hasMatch(text)
            ? null
            : AppStrings.identifierCodeInvalid,
        onSubmit: (code) async {
          await api.verifyIdentifier(kind, code);
          return code;
        },
      ),
    );
    if (done != null) ref.invalidate(myIdentifiersProvider);
  }
}

/// One text field, one action. Stays open and shows the reason on failure.
class _InputDialog extends StatefulWidget {
  const _InputDialog({
    required this.title,
    required this.body,
    required this.hint,
    required this.action,
    required this.keyboardType,
    required this.validate,
    required this.onSubmit,
  });

  final String title;
  final String body;
  final String hint;
  final String action;
  final TextInputType keyboardType;
  final String? Function(String text) validate;
  final Future<String> Function(String text) onSubmit;

  @override
  State<_InputDialog> createState() => _InputDialogState();
}

class _InputDialogState extends State<_InputDialog> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final text = _controller.text.trim();
    final invalid = widget.validate(text);
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.onSubmit(text);
      if (mounted) Navigator.of(context).pop(result);
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.body),
          const SizedBox(height: Insets.lg),
          TextField(
            key: IdentifierStatus.inputKey,
            controller: _controller,
            autofocus: true,
            keyboardType: widget.keyboardType,
            decoration: InputDecoration(
              hintText: widget.hint,
              errorText: _error,
              errorMaxLines: 3,
            ),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(AppStrings.cancel),
        ),
        FilledButton(
          key: IdentifierStatus.submitKey,
          onPressed: _busy ? null : _submit,
          child: Text(widget.action),
        ),
      ],
    );
  }
}
