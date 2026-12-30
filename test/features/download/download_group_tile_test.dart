import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/download/domain/entities/download_item.dart';
import 'package:soplay/features/download/domain/entities/download_status.dart';
import 'package:soplay/features/download/presentation/bloc/downloads_state.dart';
import 'package:soplay/features/download/presentation/widgets/download_group_tile.dart';

void main() {
  testWidgets('an episode is named in the viewer\'s language', (tester) async {
    Localization.load(
      const Locale('uz'),
      translations: Translations(
        jsonDecode(File('assets/translations/uz.json').readAsStringSync())
            as Map<String, dynamic>,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DownloadGroupTile(
            group: const DownloadGroup(
              key: 'k',
              items: [
                DownloadItem(
                  id: '1',
                  contentUrl: 'u',
                  provider: 'p',
                  title: 'Frieren',
                  sourceUrl: 's',
                  relativePath: 'r',
                  createdAt: 1,
                  status: DownloadStatus.completed,
                  isSerial: true,
                  episodeNumber: 7,
                ),
              ],
            ),
            thumbnailOf: (_) => null,
            onOpen: (_) {},
            onPauseResume: (_) {},
            onRetry: (_) {},
            onRemove: (_) {},
            onExport: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('7-qism'), findsOneWidget);
  });
}
