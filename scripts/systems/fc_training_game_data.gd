extends Node

const STAT_LABELS := {
	"finishing":"골 결정력","free_kick_taking":"프리킥","long_shots":"중거리 슈팅",
	"dribbling":"드리블","first_touch":"퍼스트 터치","passing":"패스","vision":"시야",
	"pace":"주력","acceleration":"가속력","stamina":"지구력","strength":"몸싸움",
	"positioning":"위치 선정","heading":"헤더","agility":"민첩성","balance":"균형",
	"technique":"기술","jumping_reach":"점프력","off_the_ball":"오프 더 볼"
}

func get_equipped_skill_level(_player: Dictionary, _skill_id: String) -> int:
	return 0
