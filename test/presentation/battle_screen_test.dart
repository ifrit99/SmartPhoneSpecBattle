import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spec_battle_game/data/sound_service.dart';
import 'package:spec_battle_game/domain/enums/element_type.dart';
import 'package:spec_battle_game/domain/models/character.dart';
import 'package:spec_battle_game/domain/models/stats.dart';
import 'package:spec_battle_game/presentation/screens/battle_screen.dart';
import 'package:spec_battle_game/presentation/battle/battle_cue.dart';
import 'package:spec_battle_game/presentation/widgets/battle/battle_sprite.dart';

void main() {
  for (final size in [const Size(360, 640), const Size(430, 932)]) {
    testWidgets('$size で96pxのキャラが突進してもHP表示と重ならない', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await SoundService().setBgmMuted(true);
      await tester.pumpWidget(MaterialApp(
        home: BattleScreen(player: _character('フレア'), enemy: _character('アクア')),
      ));
      for (final sprite
          in tester.widgetList<BattleSprite>(find.byType(BattleSprite))) {
        expect(sprite.height, 96);
        sprite.controller.play(SpriteState.attack);
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final portraits = find.descendant(
        of: find.byType(BattleSprite),
        matching: find.byType(Image),
      );
      expect(portraits, findsNWidgets(2));
      for (var i = 0; i < 2; i++) {
        final rect = tester.getRect(portraits.at(i));
        expect(rect.size, const Size.square(96));
        for (final label in ['HP', '100/100']) {
          expect(
              rect.overlaps(tester.getRect(find.text(label).at(i))), isFalse);
        }
      }
    });
  }

  tearDown(() async {
    await SoundService().setBgmMuted(false);
  });

  testWidgets('バトル背景画像と既存HUD/HP/ログ導線を表示する', (tester) async {
    await SoundService().setBgmMuted(true);

    await tester.pumpWidget(
      MaterialApp(
        home: BattleScreen(
          player: _character('プレイヤー'),
          enemy: _character('敵'),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.byWidgetPredicate((widget) {
        if (widget is! Image) return false;
        final image = widget.image;
        return image is AssetImage &&
            image.assetName == 'assets/images/battle_bg.png' &&
            widget.fit == BoxFit.cover &&
            widget.alignment == Alignment.topCenter;
      }),
      findsOneWidget,
    );
    expect(find.text('TURN 1'), findsOneWidget);
    expect(find.text('プレイヤー'), findsOneWidget);
    expect(find.text('敵'), findsOneWidget);
    expect(find.text('HP'), findsNWidgets(2));
    expect(find.text('サポートコマンドを選択'), findsOneWidget);
    expect(find.text('BGM'), findsOneWidget);
    expect(find.text('SE'), findsOneWidget);
  });
}

Character _character(String name) {
  const stats = Stats(hp: 100, maxHp: 100, atk: 20, def: 12, spd: 10);
  return Character(
    name: name,
    element: ElementType.fire,
    baseStats: stats,
    currentStats: stats,
    skills: const [],
  );
}
