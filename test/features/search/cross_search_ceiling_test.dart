// Unticking one source of three hundred used to turn the search of the sixty
// healthiest into one of the other 299, five at a time.
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/profile/domain/entities/provider_entity.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_bloc.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_event.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_state.dart';
import 'package:soplay/features/search/domain/entities/cross_search_result.dart';
import 'package:soplay/features/search/domain/services/cross_search_engine.dart';
import 'package:soplay/features/search/presentation/pages/cross_search_page.dart';

class _Translations extends AssetLoader {
  const _Translations();
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      jsonDecode(File('assets/translations/en.json').readAsStringSync())
          as Map<String, dynamic>;
}

class _Providers extends Cubit<ProviderState> implements ProviderBloc {
  _Providers(super.initialState);
  @override
  void add(ProviderEvent event) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Hive implements HiveService {
  _Hive(this.stored);
  List<String> stored;

  @override
  List<String> getCrossSearchProviders() => stored;

  @override
  Future<void> setCrossSearchProviders(List<String> ids) async => stored = ids;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine implements CrossSearchEngine {
  List<String> asked = const [];

  @override
  List<ProviderRef> planLegs(
    List<ProviderRef> set, {
    int limit = CrossSearchEngine.maxLegs,
  }) => set.take(limit).toList();

  @override
  Stream<ProviderSearchResult> search({
    required List<ProviderRef> set,
    required String query,
    int page = 1,
    int concurrency = 5,
    Duration perProviderTimeout = const Duration(seconds: 10),
  }) {
    asked = [for (final ref in set) ref.id];
    return Stream.fromIterable([
      for (final ref in set)
        ProviderSearchResult(
          provider: ref,
          items: const [],
          status: ProviderSearchStatus.empty,
        ),
    ]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _sources = [
  for (var i = 0; i < 300; i++)
    ProviderEntity(
      id: 'p$i',
      name: 'Source $i',
      image: '',
      url: '',
      description: '',
      domains: const [],
    ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Engine engine;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  Future<void> open(WidgetTester tester, List<String> stored) async {
    await getIt.reset();
    addTearDown(getIt.reset);
    engine = _Engine();
    getIt.registerSingleton<CrossSearchEngine>(engine);
    getIt.registerSingleton<HiveService>(_Hive(stored));
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bloc = _Providers(
      ProviderLoaded(providers: _sources, currentProviderId: 'p0'),
    );
    addTearDown(bloc.close);
    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: const [Locale('en')],
        startLocale: const Locale('en'),
        path: 'assets/translations',
        assetLoader: const _Translations(),
        saveLocale: false,
        child: Builder(
          builder: (context) => BlocProvider<ProviderBloc>.value(
            value: bloc,
            child: MaterialApp(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              home: const CrossSearchPage(initialQuery: 'naruto'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('everything but one is still a search of sixty', (tester) async {
    await open(tester, const []);
    expect(engine.asked, hasLength(60));

    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Source 0'));
    await tester.pumpAndSettle();
    const said =
        'Quick search covers 60 of 299 sources. '
        'Choose sources to search a specific one.';
    expect(find.text(said), findsOneWidget);

    await tester.tap(find.text('Apply (299)'));
    await tester.pumpAndSettle();
    expect(engine.asked, hasLength(60));
    expect(engine.asked, isNot(contains('p0')));
    expect(find.text(said), findsOneWidget);
  });

  testWidgets('a choice of a few is asked whole', (tester) async {
    await open(tester, const ['p7', 'p299']);
    expect(engine.asked, ['p7', 'p299']);
  });
}
