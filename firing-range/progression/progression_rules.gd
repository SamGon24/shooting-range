class_name ProgressionRules
extends Resource
## XP awards, weapon level thresholds and attachment unlock levels.

## XP for an opponent bot eliminated by the player's shot.
@export_range(0, 1000) var kill_xp: int = 100
## Extra XP when that elimination was a headshot.
@export_range(0, 1000) var headshot_bonus_xp: int = 50
## XP for downing a range dummy (they respawn, so this stays small).
@export_range(0, 1000) var dummy_kill_xp: int = 10
## XP for finishing a challenge, plus a bonus for its medal.
@export_range(0, 2000) var challenge_xp: int = 100
@export var medal_bonus_xp: Dictionary[String, int] = {"Bronze": 100, "Silver": 200, "Gold": 400}
## Total XP needed to reach each level; index 0 is level 1 at 0 XP.
@export var level_xp: PackedInt32Array = PackedInt32Array([0, 400, 1000, 2000, 3500])
## Weapon level that unlocks each attachment, by attachment id. Anything not
## listed is available from level 1.
@export var unlock_levels: Dictionary[StringName, int] = {}


func max_level() -> int:
	return level_xp.size()


func level_for(xp: int) -> int:
	var level: int = 1
	for index: int in level_xp.size():
		if xp >= level_xp[index]:
			level = index + 1
	return level


## Total XP at which `level` starts, or -1 above the cap.
func xp_for_level(level: int) -> int:
	return level_xp[level - 1] if level >= 1 and level <= level_xp.size() else -1


func unlock_level(attachment: AttachmentData) -> int:
	return clampi(unlock_levels.get(attachment.id, 1), 1, max_level()) if attachment != null else 1


func medal_bonus(medal: String) -> int:
	return medal_bonus_xp.get(medal, 0)
