import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/features/comments/domain/entities/comment_author.dart';
import 'package:soplay/features/comments/domain/entities/comment_entity.dart';
import 'package:soplay/features/comments/presentation/widgets/comment_card.dart';

class _Uzbek extends AssetLoader {
  const _Uzbek();
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      jsonDecode(File('assets/translations/uz.json').readAsStringSync())
          as Map<String, dynamic>;
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  Future<List<String>> pump(WidgetTester tester, {double textScale = 1}) async {
    final done = <String>[];
    final at = DateTime.now().subtract(const Duration(hours: 5));
    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: const [Locale('uz')],
        startLocale: const Locale('uz'),
        path: 'assets/translations',
        assetLoader: const _Uzbek(),
        saveLocale: false,
        child: Builder(
          builder: (context) => MaterialApp(
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
              child: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 320,
                    child: CommentCard(
                      comment: CommentEntity(
                        id: 'a',
                        provider: 'p',
                        contentUrl: 'u',
                        text: 'Zo‘r',
                        parentId: null,
                        user: const CommentAuthor(
                          id: 'u2',
                          username: 'a_rather_long_user_name',
                        ),
                        likeCount: 0,
                        likedByMe: false,
                        edited: true,
                        replyCount: 12,
                        createdAt: at,
                        updatedAt: at,
                      ),
                      isOwner: false,
                      canInteract: true,
                      onLike: () => done.add('like'),
                      onReply: () => done.add('reply'),
                      onEdit: () {},
                      onDelete: () {},
                      onToggleReplies: () => done.add('replies'),
                      repliesExpanded: false,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return done;
  }

  testWidgets('the age is in the viewer\'s language', (tester) async {
    await pump(tester);
    expect(find.text('5 soat oldin'), findsOneWidget);
    expect(find.text('5h'), findsNothing);
  });

  testWidgets('Like and Reply are full-size targets', (tester) async {
    final done = await pump(tester);
    for (final icon in [
      Icons.favorite_border_rounded,
      Icons.reply_rounded,
      Icons.expand_more_rounded,
    ]) {
      final button = tester.getRect(
        find.ancestor(of: find.byIcon(icon), matching: find.byType(InkWell)),
      );
      expect(button.height, greaterThanOrEqualTo(44));
      expect(button.width, greaterThanOrEqualTo(44));
      await tester.tapAt(Offset(button.center.dx, button.top + 2));
    }
    expect(done, ['like', 'reply', 'replies']);
  });

  testWidgets('nothing runs off a narrow card with large text', (tester) async {
    await pump(tester, textScale: 2);
    expect(tester.takeException(), isNull);
  });
}
