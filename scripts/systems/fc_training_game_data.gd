extends Node

const STAT_LABELS := {
	"finishing":"골 결정력","free_kick_taking":"프리킥","long_shots":"중거리 슈팅",
	"dribbling":"드리블","first_touch":"퍼스트 터치","passing":"패스","vision":"시야",
	"pace":"주력","acceleration":"가속력","stamina":"지구력","strength":"몸싸움",
	"positioning":"위치 선정","heading":"헤더","agility":"민첩성","balance":"균형",
	"technique":"기술","jumping_reach":"점프력","off_the_ball":"오프 더 볼",
	"corners":"코너킥","crossing":"크로스","long_throws":"장거리 스로인","marking":"대인 방어",
	"penalty_taking":"페널티킥","tackling":"태클","aggression":"적극성","anticipation":"예측력",
	"bravery":"대담성","composure":"침착성","concentration":"집중력","decisions":"판단력",
	"determination":"승부욕","flair":"창의성","leadership":"리더십","teamwork":"팀워크",
	"work_rate":"활동량","natural_fitness":"타고난 체력","aerial_reach":"공중 장악력",
	"command_of_area":"페널티 박스 장악","communication":"수비 조율","eccentricity":"골키퍼 특이성",
	"handling":"볼 핸들링","kicking":"골킥","one_on_ones":"일대일 방어","reflexes":"반사 신경",
	"rushing_out":"전진 수비","punching":"펀칭","throwing":"던지기"
}

func get_equipped_skill_level(_player: Dictionary, _skill_id: String) -> int:
	return 0
