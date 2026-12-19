import 'package:flutter/material.dart';

import '../l10n/translations.dart';
import '../services/account_service.dart';
import '../services/frame_catalog.dart';
import '../services/player_profile.dart';
import '../widgets/level_avatar.dart';
import '../widgets/menu_ui.dart';

/// Frame collection: frames unlock when their associated mission is claimed.
class FramesPage extends StatefulWidget {
  const FramesPage({super.key});

  @override
  State<FramesPage> createState() => _FramesPageState();
}

class _FramesPageState extends State<FramesPage> {
  @override
  void initState() {
    super.initState();
    AccountService.instance.connect().then((_) {
      if (AccountService.instance.userId != null) {
        AccountService.instance.requestMissions();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AccountService.instance,
      builder: (context, _) => ListenableBuilder(
        listenable: PlayerProfile.instance,
        builder: (context, _) => _buildFrames(context),
      ),
    );
  }

  Widget _buildFrames(BuildContext context) {
    final p = PlayerProfile.instance;
    final selected = p.frameAsset;
    final current = frameByAsset(selected);

    return MenuScaffold(
      title: tr('FRAMES'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MenuPanel(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                LevelAvatar(
                  name: p.name,
                  team: 0,
                  level: p.level,
                  size: 64,
                  frameAsset: selected,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('EQUIPPED'),
                        style: TextStyle(
                          color: MenuColors.navy.withValues(alpha: 0.5),
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.1,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        current?.name ?? tr('Default frame'),
                        style: const TextStyle(
                          color: MenuColors.navy,
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          MenuSectionLabel(tr('ALL FRAMES')),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: kFrames.length + 1,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 0.78,
            ),
            itemBuilder: (context, index) {
              if (index == 0) {
                return _FrameTile(
                  label: tr('Default frame'),
                  tier: tr('BASIC'),
                  asset: '',
                  selected: selected.isEmpty,
                  locked: false,
                  onTap: () => _equip(''),
                );
              }
              final frame = kFrames[index - 1];
              final unlocked = p.isFrameUnlocked(frame.asset);
              return _FrameTile(
                label: frame.name,
                tier: tr(frameTierName(frame.tier)),
                asset: frame.asset,
                selected: selected == frame.asset,
                locked: !unlocked,
                lockHint:
                    '${tr('Unlock by claiming mission:')} '
                    '${tr(kFrameMissionTitles[frame.missionKey] ?? frame.missionKey)}',
                onTap: () => _equip(frame.asset),
              );
            },
          ),
        ],
      ),
    );
  }

  void _equip(String asset) {
    final p = PlayerProfile.instance;
    if (!p.isFrameUnlocked(asset)) {
      final frame = frameByAsset(asset);
      final missionKey = frame?.missionKey;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${tr('Complete and claim mission:')} '
            '${tr(kFrameMissionTitles[missionKey] ?? '')}',
          ),
        ),
      );
      return;
    }
    p.setFrame(asset);
    setState(() {});
    final frame = frameByAsset(asset);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${tr('Equipped')}: ${frame?.name ?? tr('Default frame')}',
        ),
      ),
    );
  }
}

class _FrameTile extends StatelessWidget {
  final String label;
  final String tier;
  final String asset;
  final bool selected;
  final bool locked;
  final String? lockHint;
  final VoidCallback onTap;

  const _FrameTile({
    required this.label,
    required this.tier,
    required this.asset,
    required this.selected,
    required this.locked,
    this.lockHint,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = PlayerProfile.instance;
    return GestureDetector(
      onTap: locked
          ? () {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(lockHint ?? tr('Locked'))));
            }
          : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white, Color(0xFFEAF3FC)],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? MenuColors.goldDeep : Colors.white,
            width: selected ? 2.4 : 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: MenuColors.navy.withValues(alpha: selected ? 0.2 : 0.1),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              children: [
                Opacity(
                  opacity: locked ? 0.6 : 1,
                  child: LevelAvatar(
                    name: p.name,
                    team: 0,
                    level: p.level,
                    size: 96,
                    frameAsset: asset,
                  ),
                ),
                if (locked)
                  const Positioned(
                    top: 3,
                    right: 3,
                    child: Icon(
                      Icons.lock_rounded,
                      color: Color(0xFF33445C),
                      size: 18,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              tr(label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: MenuColors.navy,
                fontSize: 11,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              locked ? (lockHint ?? tr('Locked')) : tier,
              maxLines: locked ? 2 : 1,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: locked
                    ? MenuColors.navy.withValues(alpha: 0.68)
                    : MenuColors.navy.withValues(alpha: 0.5),
                fontSize: locked ? 7.5 : 8.5,
                fontWeight: FontWeight.w900,
                letterSpacing: 1,
              ),
            ),
            if (selected)
              Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: MenuColors.green,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  tr('EQUIPPED'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 7.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
