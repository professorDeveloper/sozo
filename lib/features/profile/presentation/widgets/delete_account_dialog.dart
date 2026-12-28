import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/auth/domain/repositories/auth_repository.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_event.dart';

/// Asks, deletes, and signs this device out once the server has done it.
Future<void> showDeleteAccountDialog(BuildContext context) async {
  final auth = context.read<AuthBloc>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final deleted = await showDialog<bool>(
    context: context,
    builder: (_) => const DeleteAccountDialog(),
  );
  if (deleted != true) return;
  auth.add(const AuthAccountDeleted());
  messenger?.showSnackBar(
    SnackBar(content: Text('profile.delete_account_done'.tr())),
  );
}

/// Pops true once the account is gone.
class DeleteAccountDialog extends StatefulWidget {
  const DeleteAccountDialog({super.key});

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final TextEditingController _password = TextEditingController();

  /// Only an account that has one is asked for it, and only the server knows.
  bool _asksPassword = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_busy || (_asksPassword && _password.text.isEmpty)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await getIt<AuthRepository>().deleteAccount(
      password: _asksPassword ? _password.text : null,
    );
    if (!mounted) return;
    if (result is Success) {
      Navigator.of(context).pop(true);
      return;
    }
    final error = (result as Failure).error;
    setState(() {
      _busy = false;
      if (error is PasswordNeeded) {
        _asksPassword = true;
        _error = error.wrong ? 'profile.delete_account_wrong'.tr() : null;
      } else {
        _error = 'profile.delete_account_failed'.tr();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'profile.delete_account'.tr(),
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'profile.delete_account_confirm'.tr(),
                style: const TextStyle(color: AppColors.textSecondary),
              ),
              if (_asksPassword) ...[
                const SizedBox(height: 16),
                TextField(
                  controller: _password,
                  autofocus: true,
                  obscureText: true,
                  enabled: !_busy,
                  autofillHints: const [AutofillHints.password],
                  onSubmitted: (_) => _delete(),
                  style: const TextStyle(color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'auth.password_hint'.tr(),
                  ),
                ),
              ],
              if (error != null) ...[
                const SizedBox(height: 12),
                Text(error, style: const TextStyle(color: AppColors.error)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(false),
            child: Text(
              'general.cancel'.tr(),
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ),
          TextButton(
            onPressed: _busy ? null : _delete,
            child: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    'general.delete'.tr(),
                    style: const TextStyle(
                      color: AppColors.error,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
