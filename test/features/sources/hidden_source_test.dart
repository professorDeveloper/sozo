import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/content/content_mode.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/extractor/provider_manager.dart';
import 'package:soplay/core/js/provider_registry.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/features/profile/domain/entities/provider_entity.dart';
import 'package:soplay/features/profile/domain/entities/providers_snapshot.dart';
import 'package:soplay/features/profile/domain/usecases/get_providers_usecase.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_bloc.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_event.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_state.dart';
import 'package:soplay/features/profile/presentation/widgets/provider_quick_switch.dart';

class _Translations extends AssetLoader {
  const _Translations();
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      jsonDecode(File('assets/translations/en.json').readAsStringSync())
          as Map<String, dynamic>;
}

class _Providers implements GetProvidersUseCase {
  @override
  Future<Result<ProvidersSnapshot>> call() async => Success(
    ProvidersSnapshot(
      providers: [for (final id in _ids) _source(id)],
      fromCache: false,
    ),
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Manager implements ProviderManager {
  List<String> known = [];
  @override
  void updateProviders(List<ProviderEntity> providers, {bool offline = false}) {
    known = [for (final p in providers) p.id];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Registry implements ProviderRegistry {
  @override
  void invalidate() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _ids = ['one', 'two', 'three'];

ProviderEntity _source(String id) => ProviderEntity(
  id: id,
  name: 'Source $id',
  image: '',
  url: '',
  description: '',
  domains: const [],
);

List<String> _shown(ProviderBloc bloc) => [
  for (final p in (bloc.state as ProviderLoaded).providers)
    if (_ids.contains(p.id)) p.id,
];

List<String> _hidden(ProviderBloc bloc) => [
  for (final p in (bloc.state as ProviderLoaded).hidden) p.id,
];

void main() {
  late Directory dir;
  late HiveService hive;
  late _Manager manager;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('sozo_hidden_');
    Hive.init(dir.path);
    await Hive.openBox(AppConstants.authBox);
    await Hive.openBox(AppConstants.settingsBox);
    hive = HiveService();
    await hive.saveCurrentProvider('one');
    getIt.registerSingleton<HiveService>(hive);
    manager = _Manager();
  });
  tearDown(() async {
    await getIt.reset();
    await Hive.close();
    dir.deleteSync(recursive: true);
  });

  Future<ProviderBloc> open() async {
    final bloc = ProviderBloc(
      useCase: _Providers(),
      hiveService: hive,
      providerManager: manager,
      providerRegistry: _Registry(),
    );
    final loaded = bloc.stream.firstWhere((s) => s is ProviderLoaded);
    bloc.add(const ProviderLoad());
    await loaded.timeout(const Duration(seconds: 10));
    return bloc;
  }

  Future<void> send(ProviderBloc bloc, ProviderEvent event) async {
    bloc.add(event);
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }

  test('a hidden source leaves the list and stays away after a restart, but '
      'what was saved from it can still be opened', () async {
    final bloc = await open();
    await send(bloc, const ProviderHide('two'));
    expect(_shown(bloc), ['one', 'three']);
    expect(_hidden(bloc), ['two']);
    await bloc.close();

    final again = await open();
    expect(_shown(again), ['one', 'three']);
    expect(_hidden(again), ['two']);
    expect(manager.known, containsAll(_ids));
    await again.close();
  });

  test('bringing it back puts it where it was', () async {
    final bloc = await open();
    await send(bloc, const ProviderHide('two'));
    await send(bloc, const ProviderHide('two', hidden: false));
    expect(_shown(bloc), _ids);
    expect(_hidden(bloc), isEmpty);
    await bloc.close();
  });

  test('the source in use stays, and choosing a hidden one brings it '
      'back', () async {
    final bloc = await open();
    await send(bloc, const ProviderHide('one'));
    expect(_shown(bloc), _ids);

    await send(bloc, const ProviderHide('two'));
    await send(bloc, const ProviderSelect('two'));
    expect(_shown(bloc), contains('two'));
    expect(hive.getHiddenProviders(), isNot(contains('two')));
    await bloc.close();
  });

  testWidgets('a long press in the source sheet hides, and the same sheet '
      'brings it back', (tester) async {
    debugPhoneLayout = true;
    addTearDown(() => debugPhoneLayout = false);
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(EasyLocalization.ensureInitialized);
    final bloc = (await tester.runAsync(open))!;
    final state = bloc.state as ProviderLoaded;
    await tester.runAsync(() async {
      await tester.pumpWidget(
        EasyLocalization(
          supportedLocales: const [Locale('en')],
          path: 'assets/translations',
          assetLoader: const _Translations(),
          child: Builder(
            builder: (context) => BlocProvider<ProviderBloc>.value(
              value: bloc,
              child: MaterialApp(
                localizationsDelegates: context.localizationDelegates,
                supportedLocales: context.supportedLocales,
                locale: context.locale,
                home: Scaffold(
                  body: ProviderQuickSwitchSheet(
                    favorites: const [],
                    all: state.providers,
                    mode: ContentMode.video,
                    currentProviderId: 'one',
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();

    Future<void> tap(Finder what) async {
      await tester.ensureVisible(what);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(what);
        await Future<void>.delayed(const Duration(milliseconds: 80));
      });
      await tester.pumpAndSettle();
    }

    await tester.longPress(find.text('Source one'));
    await tester.pumpAndSettle();
    expect(find.text('Hide this source'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Source two'));
    await tester.pumpAndSettle();
    await tap(find.text('Hide this source'));
    expect(find.text('Source two'), findsNothing);
    expect(find.text('Source two is hidden'), findsNothing);

    await tap(find.text('Hidden · 1'));
    expect(find.text('Hidden sources'), findsOneWidget);
    await tap(find.text('Show'));
    expect(find.text('Hidden sources'), findsNothing);
    expect(find.text('Source two'), findsOneWidget);
    expect(find.text('Hidden · 1'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(bloc.close);
  });
}
