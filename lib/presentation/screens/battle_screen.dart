import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import '../../domain/models/character.dart';
import '../../domain/models/portrait_id.dart';
import '../../domain/enums/element_type.dart';
import '../../domain/enums/battle_tactic.dart';
import '../../domain/services/battle_engine.dart';
import '../../data/sound_service.dart';
import '../battle/battle_cue.dart';
import '../theme/app_colors.dart';
import '../widgets/battle/battle_sprite.dart';
import '../widgets/battle/battle_vfx_layer.dart';
import '../widgets/battle/skill_name_banner.dart';
import '../widgets/stat_bar.dart';
import '../widgets/damage_popup.dart';
import '../../domain/services/enemy_generator.dart';
import '../../domain/services/service_locator.dart';
import 'result_screen.dart';

/// バトル画面 — 自動バトルのアニメーション表示
class BattleScreen extends StatefulWidget {
  final Character player;
  final Character enemy;
  final String? enemyDeviceId;
  final EnemyDifficulty enemyDifficulty;
  final bool isCpuBattle;
  final BattleTactic playerTactic;

  const BattleScreen({
    super.key,
    required this.player,
    required this.enemy,
    this.enemyDeviceId,
    this.enemyDifficulty = EnemyDifficulty.normal,
    this.isCpuBattle = true,
    this.playerTactic = BattleTactic.balanced,
  });

  @override
  State<BattleScreen> createState() => _BattleScreenState();
}

class _BattleScreenState extends State<BattleScreen> {
  late BattleResult _result;
  List<BattleLogEntry> _displayedLog = [];
  int _currentLogIndex = 0;
  bool _supportSelected = false;
  bool _battleComplete = false;
  bool _playbackAborted = false;

  late Character _currentPlayer;
  late Character _currentEnemy;

  // アニメーション・演出用
  final List<Widget> _popups = [];
  Widget? _skillBanner;
  int _currentTurn = 1;
  final BattleSpriteController _playerSprite = BattleSpriteController();
  final BattleSpriteController _enemySprite = BattleSpriteController();
  final BattleVfxController _vfx = BattleVfxController();
  final GlobalKey _fieldKey = GlobalKey();
  final GlobalKey _playerSpriteKey = GlobalKey();
  final GlobalKey _enemySpriteKey = GlobalKey();

  // サウンドサービス
  final SoundService _sound = SoundService();
  final List<double> _playbackSpeeds = const [1.0, 1.5, 2.0, 3.0];
  double _playbackSpeed = 1.0;

  final ScrollController _logScrollController = ScrollController();
  bool _didPrecacheBattleSprites = false;

  @override
  void initState() {
    super.initState();
    _currentPlayer = widget.player;
    _currentEnemy = widget.enemy;
    // バトル開始前にプレイヤーの支援コマンド選択を待つ
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didPrecacheBattleSprites) {
      return;
    }
    _didPrecacheBattleSprites = true;
    for (final character in [widget.player, widget.enemy]) {
      final path = PortraitId.fromCharacter(character).battleAsset;
      unawaited(
        precacheImage(
          AssetImage(path),
          context,
          onError: (Object _, StackTrace? __) {},
        ),
      );
    }
  }

  @override
  void dispose() {
    _playerSprite.dispose();
    _enemySprite.dispose();
    _vfx.dispose();
    _logScrollController.dispose();
    _sound.stopBgmImmediate(); // 画面離脱時にBGMを確実に停止
    super.dispose();
  }

  void _runBattle(BattleSupportCommand supportCommand) {
    setState(() {
      _supportSelected = true;
    });

    ServiceLocator().analyticsService.logEvent(
      'battle_start',
      params: {
        'mode': widget.isCpuBattle ? 'cpu' : 'friend',
        'difficulty': widget.enemyDifficulty.name,
        'tactic': widget.playerTactic.name,
        'support': supportCommand.name,
      },
    );

    final engine = BattleEngine();
    _result = engine.executeBattle(
      widget.player,
      widget.enemy,
      playerTactic: widget.playerTactic,
      supportCommand: supportCommand,
    );

    // バトルBGM + 開始SEを再生
    _sound.playBgm();
    _sound.playBattleStart();

    // ログを順次表示するアニメーション
    _showNextLog();
  }

  /// 現行の名前一致（RFC §9-2）。同名キャラの誤判定は本タスクでは変えない。
  bool _isPlayerActor(BattleLogEntry entry) {
    return entry.actorName == _currentPlayer.name ||
        entry.actorName == widget.player.name;
  }

  /// バトルログを順次再生する（RFC §3 のビート構造）。
  Future<void> _showNextLog() async {
    while (_currentLogIndex < _result.log.length) {
      if (!mounted || _playbackAborted) return;

      final entry = _result.log[_currentLogIndex];

      // ターン更新の検知
      if (entry.message.contains('--- ターン')) {
        final match = RegExp(r'ターン (\d+)').firstMatch(entry.message);
        if (match != null) {
          setState(() {
            _currentTurn = int.parse(match.group(1)!);
          });
        }
      }

      // アクションに応じた効果音を再生
      if (entry.actionType == BattleActionType.attack) {
        _sound.playAttack();
      } else if (entry.actionType == BattleActionType.defend) {
        if (entry.healing > 0) {
          _sound.playHeal();
        } else {
          _sound.playDefend();
        }
      }

      final isPlayerActor = _isPlayerActor(entry);

      if (entry.actionType == BattleActionType.skill) {
        if (entry.healing > 0) {
          _sound.playHeal();
        } else {
          _sound.playSkill();
        }
        if (entry.actionName.isNotEmpty) {
          final actor = isPlayerActor ? _currentPlayer : _currentEnemy;
          _showSkillBanner(entry.actionName, actor.element);
        }
      }

      if (!mounted || _playbackAborted) return;

      final cue = resolve(entry, isPlayerActor: isPlayerActor);
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      final beatMs =
          reduceMotion ? 0 : scaleDurationMs(cue.beatMs, _playbackSpeed);
      if (cue.actorState != null) {
        (isPlayerActor ? _playerSprite : _enemySprite).play(cue.actorState!);
      }

      final peakMs = (beatMs * 0.4).round();
      if (peakMs > 0) {
        await Future.delayed(Duration(milliseconds: peakMs));
      }
      if (!mounted || _playbackAborted) return;

      setState(() {
        _displayedLog.add(entry);
        _applyEntryResult(entry, isPlayerActor);
      });
      if (cue.targetState != null) {
        _playTarget(entry, isPlayerActor, cue.targetState!);
      }
      _spawnVfx(cue, entry, isPlayerActor);
      _scrollLogToBottom();

      _currentLogIndex++;

      final restMs = beatMs - peakMs;
      if (restMs > 0) {
        await Future.delayed(Duration(milliseconds: restMs));
      }
      if (!mounted || _playbackAborted) return;

      // 次のログまでのウェイト
      await Future.delayed(Duration(milliseconds: _logDelayMs));
    }

    // ログ再生完了
    if (mounted && !_playbackAborted) {
      // バトルBGMを停止し、結果SEを再生
      await _sound.stopBgmImmediate();
      if (_result.playerWon) {
        _sound.playVictory();
      } else {
        _sound.playDefeat();
      }
      _applyOutcomeStates();
      setState(() {
        _battleComplete = true;
      });
    }
  }

  /// HP / ダメージ数値は現行と同じ actor 名前一致で反映する。
  void _applyEntryResult(BattleLogEntry entry, bool isPlayerActor) {
    if (entry.damage > 0) {
      if (isPlayerActor) {
        final newHp = max(0, _currentEnemy.currentStats.hp - entry.damage);
        _currentEnemy = _currentEnemy.withHp(newHp);
        _addDamagePopup(entry.damage, false, entry.isCritical, false);
      } else {
        final newHp = max(0, _currentPlayer.currentStats.hp - entry.damage);
        _currentPlayer = _currentPlayer.withHp(newHp);
        _addDamagePopup(entry.damage, true, entry.isCritical, false);
      }
      return;
    }
    if (entry.healing > 0) {
      if (isPlayerActor) {
        final newHp = min(_currentPlayer.currentStats.maxHp,
            _currentPlayer.currentStats.hp + entry.healing);
        _currentPlayer = _currentPlayer.withHp(newHp);
        _addDamagePopup(entry.healing, true, false, true);
      } else {
        final newHp = min(_currentEnemy.currentStats.maxHp,
            _currentEnemy.currentStats.hp + entry.healing);
        _currentEnemy = _currentEnemy.withHp(newHp);
        _addDamagePopup(entry.healing, false, false, true);
      }
    }
  }

  void _playTarget(
    BattleLogEntry entry,
    bool isPlayerActor,
    SpriteState targetState,
  ) {
    final targetIsPlayer = entry.damage > 0 ? !isPlayerActor : isPlayerActor;
    (targetIsPlayer ? _playerSprite : _enemySprite).play(targetState);
  }

  void _spawnVfx(BattleCue cue, BattleLogEntry entry, bool isPlayerActor) {
    if (cue.vfxKinds.isEmpty) {
      return;
    }
    final fieldSize = _fieldSize();
    final actorRect = _spriteRect(
      isPlayerActor ? _playerSpriteKey : _enemySpriteKey,
      fieldSize,
    );
    final targetIsPlayer = entry.damage > 0 ? !isPlayerActor : isPlayerActor;
    final targetRect = _spriteRect(
      targetIsPlayer ? _playerSpriteKey : _enemySpriteKey,
      fieldSize,
    );
    final actor = isPlayerActor ? _currentPlayer : _currentEnemy;
    final color = elementColor(actor.element);
    final crit = cue.vfxKinds.contains(VfxKind.crit);

    for (final kind in cue.vfxKinds) {
      if (kind == VfxKind.crit) {
        _vfx.spawn(
          VfxKind.flash,
          target: targetRect,
          color: Colors.white,
          crit: true,
        );
        continue;
      }
      final rect = kind == VfxKind.ring ? actorRect : targetRect;
      _vfx.spawn(kind, target: rect, color: color, crit: crit);
    }
  }

  Size _fieldSize() {
    final box = _fieldKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) {
      return Size.zero;
    }
    return box.size;
  }

  Rect _spriteRect(GlobalKey key, Size fieldSize) {
    final spriteBox = key.currentContext?.findRenderObject() as RenderBox?;
    final fieldBox = _fieldKey.currentContext?.findRenderObject() as RenderBox?;
    if (spriteBox == null ||
        fieldBox == null ||
        !spriteBox.hasSize ||
        !fieldBox.hasSize) {
      return Rect.fromCenter(
        center: Offset(fieldSize.width / 2, fieldSize.height / 2),
        width: 48,
        height: 48,
      );
    }
    final topLeft = fieldBox.globalToLocal(spriteBox.localToGlobal(Offset.zero));
    return topLeft & spriteBox.size;
  }

  void _applyOutcomeStates() {
    if (_result.playerWon) {
      _playerSprite.play(SpriteState.victory);
      _enemySprite.play(SpriteState.defeat);
    } else {
      _playerSprite.play(SpriteState.defeat);
      _enemySprite.play(SpriteState.victory);
    }
  }

  void _skipToEnd() {
    _playbackAborted = true;
    _playerSprite.stopAll();
    _enemySprite.stopAll();
    _vfx.clear();

    // バトルBGMを停止し、結果SEを再生
    _sound.stopBgmImmediate();
    if (_result.playerWon) {
      _sound.playVictory();
    } else {
      _sound.playDefeat();
    }

    setState(() {
      _displayedLog = List.from(_result.log);
      _currentLogIndex = _result.log.length;
      _battleComplete = true;
      _skillBanner = null;

      // 実際の最終HPを反映
      _currentPlayer = _currentPlayer.withHp(_result.finalPlayerHp);
      _currentEnemy = _currentEnemy.withHp(_result.finalEnemyHp);
    });
    _applyOutcomeStates();
    _scrollLogToBottom();
  }

  void _scrollLogToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_logScrollController.hasClients) return;
      _logScrollController.animateTo(
        _logScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  int get _logDelayMs => (800 / _playbackSpeed).round().clamp(220, 800);

  void _cyclePlaybackSpeed() {
    final currentIndex = _playbackSpeeds.indexOf(_playbackSpeed);
    final nextIndex = (currentIndex + 1) % _playbackSpeeds.length;
    SoundService().playButton();
    setState(() {
      _playbackSpeed = _playbackSpeeds[nextIndex];
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D1B2A),
      body: Stack(
        children: [
          // 戦場背景。cover + 上寄せで下部2/3の暗部を残し、battle スプライトの可読性を確保する
          const Positioned.fill(
            child: Image(
              image: AssetImage('assets/images/battle_bg.png'),
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
            ),
          ),
          SafeArea(
            child: Stack(
              children: [
                Column(
                  children: [
                    // バトルフィールド上部
                    _buildBattleField(),
                    // バトルログ
                    Expanded(child: _buildBattleLog()),
                    // ボタン
                    _buildActionButtons(),
                  ],
                ),
                // BGM/SEミュートボタン（右上に配置）
                Positioned(
                  top: 8,
                  right: 8,
                  child: StatefulBuilder(
                    builder: (context, setIconState) {
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildMuteButton(
                            label: 'BGM',
                            isMuted: _sound.isBgmMuted,
                            onIcon: Icons.music_note,
                            offIcon: Icons.music_off,
                            onTap: () {
                              _sound.toggleBgmMute();
                              setIconState(() {});
                            },
                          ),
                          const SizedBox(width: 6),
                          _buildMuteButton(
                            label: 'SE',
                            isMuted: _sound.isSeMuted,
                            onIcon: Icons.volume_up,
                            offIcon: Icons.volume_off,
                            onTap: () {
                              _sound.toggleSeMute();
                              setIconState(() {});
                            },
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBattleField() {
    final screenSize = MediaQuery.sizeOf(context);
    // 敵の上だけ音量ボタンと詠唱時の浮き上がりの余白を取る。
    final compact = screenSize.height < 500 || screenSize.width < 320;
    final charSize = compact ? 48.0 : 96.0;
    const enemySpriteTopPadding = 42.0;
    const gap = 20.0;
    const padding = 16.0;
    final playerHeight = compact ? 76.0 : charSize;
    final minHeight =
        padding * 2 + charSize + playerHeight + enemySpriteTopPadding + gap;
    final fieldHeight = (screenSize.height * 0.38).clamp(minHeight, 320.0);

    return Container(
      height: fieldHeight,
      width: double.infinity,
      padding: const EdgeInsets.all(padding),
      child: Stack(
        key: _fieldKey,
        children: [
          // ターン表示
          Align(
            alignment: Alignment.topCenter,
            child: Container(
              margin: const EdgeInsets.only(top: 0),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black45,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white24),
              ),
              child: Text(
                'TURN $_currentTurn',
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ),
          if (_skillBanner != null)
            Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: 28),
                child: _skillBanner,
              ),
            ),
          Column(
            children: [
              // 上部: 敵キャラクター
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _buildCharacterInfo(_currentEnemy, false)),
                    Padding(
                      padding: const EdgeInsets.only(
                        top: enemySpriteTopPadding,
                        right: 4,
                      ),
                      child: BattleSprite(
                        key: _enemySpriteKey,
                        character: _currentEnemy,
                        height: charSize,
                        flipHorizontal: true,
                        controller: _enemySprite,
                        playbackSpeed: _playbackSpeed,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: gap),
              // 下部: プレイヤーキャラクター
              SizedBox(
                height: playerHeight,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    BattleSprite(
                      key: _playerSpriteKey,
                      character: _currentPlayer,
                      height: charSize,
                      controller: _playerSprite,
                      playbackSpeed: _playbackSpeed,
                    ),
                    Expanded(child: _buildCharacterInfo(_currentPlayer, true)),
                  ],
                ),
              ),
            ],
          ),
          BattleVfxLayer(
            controller: _vfx,
            playbackSpeed: _playbackSpeed,
          ),
          // ダメージポップアップレイヤー
          ..._popups,
        ],
      ),
    );
  }

  Widget _buildCharacterInfo(Character char, bool isPlayer) {
    final stats = char.currentStats;
    return Padding(
      // 突進時はキャラが最大約12pxだけHP表示に近づく。
      padding:
          EdgeInsets.only(left: isPlayer ? 16 : 8, right: isPlayer ? 8 : 16),
      child: Column(
        crossAxisAlignment:
            isPlayer ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Text(
            char.name,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            'Lv.${char.level}  ${elementName(char.element)}',
            style: const TextStyle(color: Colors.white54, fontSize: 11),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          StatBar(
            label: 'HP',
            value: stats.hpPercentage,
            color: stats.hpPercentage > 0.5
                ? Colors.greenAccent
                : stats.hpPercentage > 0.2
                    ? Colors.orangeAccent
                    : Colors.redAccent,
            trailingText: '${stats.hp}/${stats.maxHp}',
            height: 10,
          ),
        ],
      ),
    );
  }

  Widget _buildBattleLog() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1B2838).withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white10),
      ),
      child: ListView.builder(
        controller: _logScrollController,
        itemCount: _displayedLog.length,
        itemBuilder: (context, index) {
          final entry = _displayedLog[index];
          final baseColor = entry.damage > 0
              ? Colors.redAccent[100]!
              : entry.healing > 0
                  ? Colors.greenAccent[100]!
                  : Colors.white70;

          // アクションタイプに応じたプレフィックスアイコン
          String prefix = '';
          if (entry.actionType == BattleActionType.attack) prefix = '⚔️ ';
          if (entry.actionType == BattleActionType.defend) prefix = '🛡️ ';
          if (entry.actionType == BattleActionType.skill) prefix = '✨ ';

          final fullMessage = prefix + entry.message;

          // スキル名がある場合は金色ハイライト
          if (entry.actionType == BattleActionType.skill &&
              entry.actionName.isNotEmpty) {
            final parts = fullMessage.split(entry.actionName);
            if (parts.length == 2) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: RichText(
                  text: TextSpan(
                    style: TextStyle(color: baseColor, fontSize: 13),
                    children: [
                      TextSpan(text: parts[0]),
                      TextSpan(
                        text: entry.actionName,
                        style: const TextStyle(
                          color: Color(0xFFFFD700),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      TextSpan(text: parts[1]),
                    ],
                  ),
                ),
              );
            }
          }

          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(
              fullMessage,
              style: TextStyle(color: baseColor, fontSize: 13),
            ),
          );
        },
      ),
    );
  }

  Widget _buildActionButtons() {
    if (!_supportSelected) {
      return _buildSupportCommandPicker();
    }

    return Container(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          if (!_battleComplete) ...[
            Expanded(
              flex: 2,
              child: OutlinedButton.icon(
                onPressed: _cyclePlaybackSpeed,
                icon: const Icon(Icons.speed, size: 18),
                label: Text(
                  'x${_playbackSpeed.toStringAsFixed(_playbackSpeed == 1.0 ? 0 : 1)}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFFFD700),
                  side: BorderSide(
                    color: const Color(0xFFFFD700).withValues(alpha: 0.45),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  backgroundColor:
                      const Color(0xFFFFD700).withValues(alpha: 0.06),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: ElevatedButton(
                onPressed: _skipToEnd,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2D3748),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'スキップ ▶▶',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
            ),
          ],
          if (_battleComplete)
            Expanded(
              child: ElevatedButton(
                onPressed: () async {
                  final nextAction = await Navigator.of(context).push<String?>(
                    MaterialPageRoute(
                      builder: (context) => ResultScreen(
                        result: _result,
                        player: widget.player,
                        enemy: widget.enemy,
                        enemyDeviceId: widget.enemyDeviceId,
                        enemyDifficulty: widget.enemyDifficulty,
                        isCpuBattle: widget.isCpuBattle,
                      ),
                    ),
                  );
                  if (mounted) {
                    Navigator.of(context).pop(nextAction);
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: _result.playerWon
                      ? const Color(0xFF00B894)
                      : const Color(0xFFE17055),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'リザルトへ',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSupportCommandPicker() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      decoration: BoxDecoration(
        color: const Color(0xFF0D1B2A),
        border: Border(
            top: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'サポートコマンドを選択',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _supportCommandButton(
                  command: BattleSupportCommand.none,
                  icon: Icons.play_arrow,
                  color: Colors.white70,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _supportCommandButton(
                  command: BattleSupportCommand.overdrive,
                  icon: Icons.flash_on,
                  color: const Color(0xFFFFD700),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _supportCommandButton(
                  command: BattleSupportCommand.barrier,
                  icon: Icons.shield,
                  color: const Color(0xFF00CEC9),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _supportCommandButton({
    required BattleSupportCommand command,
    required IconData icon,
    required Color color,
  }) {
    return OutlinedButton(
      onPressed: () {
        SoundService().playButton();
        _runBattle(command);
      },
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withValues(alpha: 0.45)),
        backgroundColor: color.withValues(alpha: 0.08),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18),
          const SizedBox(height: 4),
          Text(
            command.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            command.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 9),
          ),
        ],
      ),
    );
  }

  /// BGM/SE共通のミュートトグルボタン
  Widget _buildMuteButton({
    required String label,
    required bool isMuted,
    required IconData onIcon,
    required IconData offIcon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.black38,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isMuted ? offIcon : onIcon,
              color: Colors.white54,
              size: 18,
            ),
            const SizedBox(width: 2),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 9,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// ダメージポップアップを追加
  void _addDamagePopup(
      int value, bool isPlayerDamage, bool isCritical, bool isHealing) {
    if (!mounted) return;

    final key = UniqueKey();
    final random = Random();
    final screenWidth = MediaQuery.sizeOf(context).width;
    final offsetX =
        random.nextDouble() * (screenWidth * 0.15) - (screenWidth * 0.075);
    final baseOffset = screenWidth * 0.15;

    final popup = Positioned(
      key: key,
      top: isPlayerDamage ? null : baseOffset + random.nextDouble() * 20,
      bottom: isPlayerDamage ? baseOffset + random.nextDouble() * 20 : null,
      right: isPlayerDamage ? baseOffset + offsetX : null,
      left: isPlayerDamage ? null : baseOffset + offsetX,
      child: DamagePopup(
        value: value,
        isCritical: isCritical,
        isHealing: isHealing,
        onComplete: () {
          if (mounted) {
            setState(() {
              _popups.removeWhere((w) => w.key == key);
            });
          }
        },
      ),
    );

    setState(() {
      _popups.add(popup);
    });
  }

  /// ターン表示直下のスキル名バナーを出す。
  void _showSkillBanner(String skillName, ElementType element) {
    if (!mounted) {
      return;
    }
    setState(() {
      _skillBanner = SkillNameBanner(
        skillName: skillName,
        color: elementColor(element),
        playbackSpeed: _playbackSpeed,
        onComplete: () {
          if (mounted) {
            setState(() {
              _skillBanner = null;
            });
          }
        },
      );
    });
  }
}
