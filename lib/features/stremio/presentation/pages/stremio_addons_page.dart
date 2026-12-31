import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/system/whats_new.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/app_buttons.dart';
import 'package:soplay/features/auth/presentation/widgets/auth_widgets.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_bloc.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_event.dart';
import 'package:soplay/features/profile/presentation/widgets/settings_tiles.dart';
import 'package:soplay/features/stremio/data/stremio_addon_store.dart';
import 'package:soplay/features/stremio/data/stremio_bridge.dart';
import 'package:soplay/features/stremio/data/stremio_client.dart';
import 'package:soplay/features/stremio/domain/stremio_addon.dart';
import 'package:soplay/features/stremio/domain/stremio_defaults.dart';
import 'package:soplay/features/stremio/domain/stremio_manifest.dart';
import 'package:soplay/features/stremio/domain/stremio_urls.dart';
import 'package:soplay/features/stremio/presentation/widgets/stremio_addon_sheet.dart';
import 'package:soplay/features/stremio/presentation/widgets/stremio_widgets.dart';
import 'package:url_launcher/url_launcher.dart';

/// The Stremio addons on this device: add one by its link, switch it off,
/// change the order they are asked in, or take one of the recommended ones.
class StremioAddonsPage extends StatefulWidget {
  const StremioAddonsPage({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const StremioAddonsPage()));

  @override
  State<StremioAddonsPage> createState() => _StremioAddonsPageState();
}

class _StremioAddonsPageState extends State<StremioAddonsPage> {
  final StremioAddonStore _store = getIt<StremioAddonStore>();
  final TextEditingController _url = TextEditingController();

  /// What is being fetched: the typed link, or a recommended addon's id.
  String? _busy;
  String? _error;

  static const String _typed = '';

  @override
  void initState() {
    super.initState();
    unawaited(WhatsNew.markSeen('stremio'));
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  void _reloadProviders() {
    try {
      context.read<ProviderBloc>().add(const ProviderLoad(localOnly: true));
    } catch (_) {}
  }

  void _toast(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(text),
          action: action,
        ),
      );
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty || !mounted) return;
    setState(() {
      _url.text = text;
      _error = null;
    });
  }

  Future<void> _check(String input, {String tag = _typed}) async {
    if (_busy != null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = tag;
      _error = null;
    });
    StremioManifest? manifest;
    var manifestUrl = '';
    String? error;
    try {
      manifestUrl = StremioUrls.manifestUrl(input);
      manifest = await getIt<StremioClient>().manifest(manifestUrl);
    } catch (e) {
      error = stremioErrorText(e, (k) => k.tr());
    }
    if (!mounted) return;
    setState(() {
      _busy = null;
      _error = error;
    });
    if (manifest == null) return;

    final choice = await StremioAddonSheet.show(
      context,
      manifest: manifest,
      manifestUrl: manifestUrl,
      installed: _store.installedAs(manifest, manifestUrl) != null,
    );
    if (!mounted) return;
    switch (choice) {
      case StremioSheetChoice.add:
        await _add(manifestUrl, manifest);
      case StremioSheetChoice.configure:
        // What comes back is a new link, so the old one is only in the way.
        _url.clear();
        await _configure(manifestUrl);
      case null:
    }
  }

  Future<void> _add(String manifestUrl, StremioManifest manifest) async {
    final addon = await _store.add(manifestUrl, manifest);
    if (!mounted) return;
    _url.clear();
    _reloadProviders();
    ProviderBloc? providers;
    try {
      providers = context.read<ProviderBloc>();
    } catch (_) {}
    _toast(
      'stremio.added'.tr(namedArgs: {'name': addon.name}),
      action: providers != null && StremioBridge.isSource(manifest)
          ? SnackBarAction(
              label: 'jellyfin.use_now'.tr(),
              onPressed: () => providers?.add(ProviderSelect(addon.providerId)),
            )
          : null,
    );
  }

  Future<void> _configure(String manifestUrl) => launchUrl(
    StremioUrls.configure(manifestUrl),
    mode: LaunchMode.externalApplication,
  );

  Future<void> _toggle(StremioAddon addon, bool enabled) async {
    await _store.setEnabled(addon.id, enabled);
    if (mounted) _reloadProviders();
  }

  Future<void> _move(int from, int to) async {
    await _store.move(from, to);
    if (mounted) _reloadProviders();
  }

  Future<void> _reload(StremioAddon addon) async {
    if (_busy != null) return;
    setState(() => _busy = addon.id);
    String text;
    try {
      getIt<StremioClient>().forget();
      await getIt<StremioBridge>().reload(addon.id);
      text = 'stremio.updated'.tr(namedArgs: {'name': addon.name});
    } catch (e) {
      text = stremioErrorText(e, (k) => k.tr());
    }
    if (!mounted) return;
    setState(() => _busy = null);
    _reloadProviders();
    _toast(text);
  }

  Future<void> _remove(StremioAddon addon) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('stremio.remove'.tr()),
        content: Text(
          'stremio.remove_confirm'.tr(namedArgs: {'name': addon.name}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text('general.cancel'.tr()),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(
              'general.remove'.tr(),
              style: const TextStyle(color: AppColors.error),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _store.remove(addon.id);
    if (mounted) _reloadProviders();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: _store.revision,
      builder: (context, _, _) {
        final addons = _store.addons();
        final have = {for (final a in addons) a.manifest.id};
        final offered = [
          for (final r in StremioDefaults.recommended)
            if (!have.contains(r.id)) r,
        ];
        return SettingsPageScaffold(
          title: 'stremio.title'.tr(),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
              child: Text(
                'stremio.intro'.tr(),
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ),
            _addCard(),
            const SizedBox(height: 22),
            if (addons.isEmpty)
              _empty()
            else ...[
              SettingsLabel('stremio.installed_label'.tr()),
              SettingsCard(
                children: [
                  for (var i = 0; i < addons.length; i++) ...[
                    if (i > 0) const SettingsDivider(),
                    StremioAddonRow(
                      key: ValueKey(addons[i].id),
                      addon: addons[i],
                      busy: _busy == addons[i].id,
                      onToggle: (v) => _toggle(addons[i], v),
                      onReload: () => _reload(addons[i]),
                      onRemove: () => _remove(addons[i]),
                      onConfigure: addons[i].manifest.configurable
                          ? () => _configure(addons[i].manifestUrl)
                          : null,
                      onMoveUp: i > 0 ? () => _move(i, i - 1) : null,
                      onMoveDown: i < addons.length - 1
                          ? () => _move(i, i + 1)
                          : null,
                    ),
                  ],
                ],
              ),
              if (addons.length > 1)
                SettingsFootnote('stremio.footnote_order'.tr()),
            ],
            if (offered.isNotEmpty) ...[
              const SizedBox(height: 22),
              SettingsLabel('ext.recommended'.tr()),
              SettingsCard(
                children: [
                  for (var i = 0; i < offered.length; i++) ...[
                    if (i > 0) const SettingsDivider(),
                    StremioRecommendedRow(
                      addon: offered[i],
                      busy: _busy == offered[i].id,
                      onTap: _busy != null
                          ? null
                          : () => _check(
                              offered[i].manifestUrl,
                              tag: offered[i].id,
                            ),
                    ),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 6),
            SettingsFootnote('stremio.footnote'.tr()),
          ],
        );
      },
    );
  }

  Widget _addCard() => SettingsCard(
    children: [
      Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _url,
              enabled: _busy == null,
              autocorrect: false,
              enableSuggestions: false,
              cursorColor: AppColors.primary,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              style: const TextStyle(color: AppColors.textPrimary),
              onSubmitted: _check,
              decoration: InputDecoration(
                labelText: 'stremio.url_label'.tr(),
                labelStyle: const TextStyle(color: AppColors.textHint),
                floatingLabelStyle: TextStyle(color: AppColors.primary),
                hintText: 'https://…/manifest.json',
                hintStyle: const TextStyle(color: AppColors.textHint),
                isDense: true,
                filled: true,
                fillColor: AppColors.background,
                suffixIcon: IconButton(
                  tooltip: 'stremio.paste'.tr(),
                  icon: const Icon(
                    Icons.content_paste_rounded,
                    size: 20,
                    color: AppColors.textSecondary,
                  ),
                  onPressed: _busy == null ? _paste : null,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: AppColors.primary.withValues(alpha: 0.6),
                    width: 1.4,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (_error != null) AuthErrorBanner(message: _error),
            AppPrimaryButton(
              label: 'stremio.check'.tr(),
              icon: Icons.add_rounded,
              loading: _busy == _typed,
              onPressed: _busy == null ? () => _check(_url.text) : null,
            ),
          ],
        ),
      ),
    ],
  );

  Widget _empty() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
    child: Column(
      children: [
        Text(
          'stremio.empty_title'.tr(),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'stremio.empty_body'.tr(),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 13,
            height: 1.4,
          ),
        ),
      ],
    ),
  );
}
